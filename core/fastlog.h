#ifndef FASTLOG_H
#define FASTLOG_H

// The factory "DMA" logger built into Evo 7-9 ROMs (found in the 88590015 family by orion4096 /
// nanner55 on EvolutionM, 2021; protocol notes also from mscan, MIT licence).
//
// Connect at 62500 baud with no wake-up and send one 51-byte request:
//   <mode 0x81/0x82/0x83> <24 two-byte slots, little-endian> <checksum> <0x0D>
// The ECU then streams a frame on its own, over and over, until a request of zeros arrives:
//   0x81  24 two-byte values   frame 0x33 bytes  about 100 a second
//   0x82  24 one-byte values   frame 0x1B bytes  about 200 a second
//   0x83  5 two-byte values    frame 0x0D bytes  about 400 a second
// Frame: <0x01/0x02/0x03> <values, little-endian> <checksum> <0x0D>. Checksum = sum of the bytes before it.
//
// What a slot reads (from the ROM's own fetch routine, 88590015/8859x715 at 0x3E6B4):
//   0x0000-0x00BF  MUT ID: one byte from the MUT table's address, in the low byte.
//   0x00C0-0x01DC  MUT ID: two bytes from the MUT table's address (first byte high).
//   0x6000-0xDFFF  RAM FFFF6000-FFFFDFFF: two bytes, first byte high (low byte = address + 1).
//   0xE000-0xFFFF  RAM FFFF6000-FFFF7FFF (slot - 0x8000): one byte, in the low byte.
// In the one-byte mode (0x82) only the low byte of each slot is sent.
//
// Plain C++ so it can be tested without Qt.

#include <cstdint>
#include <cstddef>
#include <string>
#include <vector>

namespace fastlog {

enum Mode : uint8_t { M24x2 = 0x81, M24x1 = 0x82, M5x2 = 0x83 };

struct ModeInfo
{
    uint8_t request;
    uint8_t response;
    int count;          // values per frame
    int bytes;          // bytes per value
    int frame;          // frame length
    double hz;          // frames per second (approximate: set by the ECU's timer)
    const char *name;
};

inline const ModeInfo &info(Mode m)
{
    static const ModeInfo a{ 0x81, 0x01, 24, 2, 0x33, 100.0, "24 values x 2 bytes, about 100 a second" };
    static const ModeInfo b{ 0x82, 0x02, 24, 1, 0x1B, 196.0, "24 values x 1 byte, about 200 a second" };
    static const ModeInfo c{ 0x83, 0x03, 5, 2, 0x0D, 410.0, "5 values x 2 bytes, about 400 a second" };
    return m == M24x1 ? b : m == M5x2 ? c : a;
}

inline Mode modeForRate(int hz) { return hz >= 300 ? M5x2 : hz >= 150 ? M24x1 : M24x2; }

const int REQUEST_SIZE = 0x33;
const uint8_t TRAILER = 0x0D;

inline uint8_t checksum(const uint8_t *p, size_t n)
{
    unsigned s = 0;
    for (size_t i = 0; i < n; i++)
        s += p[i];
    return uint8_t(s);
}

// Something to log: a MUT ID (one byte), or a RAM address (FFFF6000-FFFFDFFF) of `size` bytes, big-endian.
struct Item
{
    int mutId = -1;
    uint32_t addr = 0;
    int size = 1;
    static Item mut(int id) { Item i; i.mutId = id; return i; }
    static Item ram(uint32_t a, int size = 1) { Item i; i.addr = a; i.size = size; return i; }
};

// One byte of a value: which slot, and whether it is the slot's high or low byte.
struct Pick { int slot; bool high; };

struct Plan
{
    Mode mode = M24x2;
    std::vector<uint16_t> words;              // request values (one per slot)
    std::vector<std::vector<Pick>> picks;     // per item, most significant byte first; empty = not read
    std::vector<std::string> why;             // per item: why it is not read
};

inline Plan plan(Mode mode, const std::vector<Item> &items)
{
    const ModeInfo &mi = info(mode);
    Plan p;
    p.mode = mode;
    p.picks.resize(items.size());
    p.why.resize(items.size());
    auto slotFor = [&](uint16_t v) -> int {
        for (size_t i = 0; i < p.words.size(); i++)
            if (p.words[i] == v) return int(i);
        if (int(p.words.size()) >= mi.count) return -1;
        p.words.push_back(v);
        return int(p.words.size()) - 1;
    };
    auto slotExists = [&](uint16_t v) -> int {
        for (size_t i = 0; i < p.words.size(); i++)
            if (p.words[i] == v) return int(i);
        return -1;
    };
    // One RAM byte: returns false when it can't be read.
    auto ramByte = [&](uint32_t a, std::vector<Pick> &out, std::string &why) -> bool {
        if (a < 0xFFFF6000u || a > 0xFFFFDFFFu) { why = "outside RAM FFFF6000-FFFFDFFF"; return false; }
        const uint16_t o = uint16_t(a & 0xFFFF);
        if (mi.bytes == 2)
        {
            int s;
            if ((s = slotExists(o)) >= 0) { out.push_back({ s, true }); return true; }          // word at a: high byte
            if (o > 0x6000 && (s = slotExists(uint16_t(o - 1))) >= 0) { out.push_back({ s, false }); return true; }
            if (o < 0xDFFF) { s = slotFor(o); if (s >= 0) { out.push_back({ s, true }); return true; } }
            else { s = slotFor(uint16_t(o - 1)); if (s >= 0) { out.push_back({ s, false }); return true; } }
            why = "no free slot"; return false;
        }
        // one-byte mode: only the low byte of a slot is sent
        int s = o <= 0x7FFF ? slotFor(uint16_t(o + 0x8000)) : slotFor(uint16_t(o - 1));
        if (s < 0) { why = "no free slot"; return false; }
        out.push_back({ s, false });
        return true;
    };
    for (size_t k = 0; k < items.size(); k++)
    {
        const Item &it = items[k];
        std::vector<Pick> out;
        std::string why;
        bool ok = true;
        if (it.mutId >= 0)
        {
            if (it.mutId <= 0xBF)
            {
                const int s = slotFor(uint16_t(it.mutId));
                if (s < 0) { ok = false; why = "no free slot"; }
                else out.push_back({ s, false });
            }
            else if (it.mutId <= 0x1DC && mi.bytes == 2)
            {
                const int s = slotFor(uint16_t(it.mutId));       // two bytes from its address: the first is high
                if (s < 0) { ok = false; why = "no free slot"; }
                else out.push_back({ s, true });
            }
            else { ok = false; why = it.mutId > 0x1DC ? "MUT ID above 0x1DC" : "MUT IDs above 0xBF need a two-byte mode"; }
        }
        else
        {
            if (it.size < 1 || it.size > 4) { ok = false; why = "size must be 1 to 4 bytes"; }
            for (int b = 0; ok && b < it.size; b++)
                ok = ramByte(it.addr + uint32_t(b), out, why);
        }
        if (ok) p.picks[k] = out;
        else p.why[k] = why;
    }
    return p;
}

// The 51-byte request. Unused slots are 0 (MUT ID 0, harmless).
inline std::vector<uint8_t> request(Mode mode, const std::vector<uint16_t> &words)
{
    std::vector<uint8_t> r(REQUEST_SIZE, 0);
    r[0] = info(mode).request;
    for (size_t i = 0; i < words.size() && i < 24; i++)
    {
        r[1 + 2 * i] = uint8_t(words[i] & 0xFF);
        r[2 + 2 * i] = uint8_t(words[i] >> 8);
    }
    r[REQUEST_SIZE - 2] = checksum(r.data(), REQUEST_SIZE - 2);
    r[REQUEST_SIZE - 1] = TRAILER;
    return r;
}

// All zeros: stops the stream (as mscan sends it).
inline std::vector<uint8_t> stopRequest() { return std::vector<uint8_t>(REQUEST_SIZE, 0); }

// Slot values of one frame (low and high byte each).
struct Frame { std::vector<uint8_t> lo, hi; };

inline double value(const Frame &f, const std::vector<Pick> &picks)
{
    if (picks.empty()) return -1;
    double v = 0;
    for (const Pick &p : picks)
    {
        if (p.slot < 0 || size_t(p.slot) >= f.lo.size()) return -1;
        v = v * 256 + (p.high ? f.hi[size_t(p.slot)] : f.lo[size_t(p.slot)]);
    }
    return v;
}

// Finds frames in the byte stream: right header, trailer and checksum. Anything else (the K-line echo of our
// own request, a partial frame at the start) is skipped a byte at a time.
class Parser
{
public:
    explicit Parser(Mode m = M24x2) { reset(m); }
    void reset(Mode m) { mode = m; buf.clear(); good = bad = skipped = 0; noChecksum = false; }
    Mode mode;
    std::vector<uint8_t> buf;
    long good = 0, bad = 0, skipped = 0;
    bool noChecksum = false;      // set if the ECU's checksums never match (then header + trailer are trusted)

    std::vector<Frame> feed(const uint8_t *p, size_t n)
    {
        std::vector<Frame> out;
        buf.insert(buf.end(), p, p + n);
        const ModeInfo &mi = info(mode);
        const size_t fl = size_t(mi.frame);
        size_t i = 0;
        while (buf.size() - i >= fl)
        {
            const uint8_t *f = buf.data() + i;
            if (f[0] == mi.response && f[fl - 1] == TRAILER)
            {
                const bool sumOk = checksum(f, fl - 2) == f[fl - 2];
                if (sumOk || noChecksum)
                {
                    Frame fr;
                    fr.lo.resize(size_t(mi.count));
                    fr.hi.resize(size_t(mi.count));
                    for (int s = 0; s < mi.count; s++)
                    {
                        fr.lo[size_t(s)] = f[1 + s * mi.bytes];
                        fr.hi[size_t(s)] = mi.bytes == 2 ? f[2 + s * mi.bytes] : 0;
                    }
                    out.push_back(fr);
                    good++;
                    i += fl;
                    continue;
                }
                bad++;
                if (good == 0 && bad >= 20) noChecksum = true;
            }
            i++;
            skipped++;
        }
        buf.erase(buf.begin(), buf.begin() + long(i));
        if (buf.size() > 4096) { skipped += long(buf.size()); buf.clear(); }
        return out;
    }
};

} // namespace fastlog

#endif // FASTLOG_H
