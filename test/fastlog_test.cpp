// g++ -std=c++17 -I. test/fastlog_test.cpp -o /tmp/fl && /tmp/fl
#include "core/fastlog.h"
#include <cassert>
#include <cstdio>
using namespace fastlog;

static std::vector<uint8_t> frame(Mode m, const std::vector<uint16_t> &vals)
{
    const ModeInfo &mi = info(m);
    std::vector<uint8_t> f(size_t(mi.frame), 0);
    f[0] = mi.response;
    for (int s = 0; s < mi.count && size_t(s) < vals.size(); s++)
    {
        f[size_t(1 + s * mi.bytes)] = uint8_t(vals[size_t(s)] & 0xFF);
        if (mi.bytes == 2) f[size_t(2 + s * mi.bytes)] = uint8_t(vals[size_t(s)] >> 8);
    }
    f[f.size() - 2] = checksum(f.data(), f.size() - 2);
    f.back() = TRAILER;
    return f;
}

int main()
{
    // request layout: header, little-endian slots, checksum, trailer (as orion4096 / mscan)
    auto r = request(M24x2, { 0x17, 0x6ACB });
    assert(r.size() == 0x33 && r[0] == 0x81 && r[1] == 0x17 && r[2] == 0 && r[3] == 0xCB && r[4] == 0x6A);
    assert(r[0x31] == checksum(r.data(), 0x31) && r[0x32] == 0x0D);
    assert(info(M24x1).frame == 0x1B && info(M5x2).frame == 0x0D && info(M24x2).frame == 0x33);

    // plan: MUT IDs take one slot each; RAM bytes next to each other share a slot in the two-byte modes
    std::vector<Item> items{ Item::mut(0x21), Item::mut(0x17), Item::ram(0xFFFFB810), Item::ram(0xFFFFB811),
                             Item::ram(0xFFFFB812), Item::ram(0xFFFFB813), Item::ram(0xFFFF6ACB, 2), Item::mut(0x1E0), Item::ram(0xFFFF4000) };
    Plan p = plan(M24x2, items);
    assert(p.words.size() == 5);                                  // 21, 17, B810, B812, 6ACB
    assert(p.picks[2].size() == 1 && p.picks[2][0].high && p.picks[3][0].slot == p.picks[2][0].slot && !p.picks[3][0].high);
    assert(p.picks[7].empty() && !p.why[7].empty());              // above 0x1DC
    assert(p.picks[8].empty());                                   // not RAM
    Frame f; f.lo = { 0xA0, 0x33, 0x05, 0x07, 0x12, 0 }; f.hi = { 0, 0, 0x04, 0x06, 0x34, 0 };
    assert(value(f, p.picks[0]) == 0xA0);
    assert(value(f, p.picks[2]) == 0x04 && value(f, p.picks[3]) == 0x05);    // B810 = high byte of word B810
    assert(value(f, p.picks[6]) == 0x3412);                       // word at 6ACB: high byte first

    // one-byte mode: low RAM uses the +0x8000 single-byte form, high RAM the word below it
    Plan q = plan(M24x1, { Item::ram(0xFFFF6ACB), Item::ram(0xFFFFB810), Item::mut(0xC5) });
    assert(q.words[0] == 0xEACB && q.words[1] == 0xB80F && !q.picks[0][0].high && !q.picks[1][0].high);
    assert(q.picks[2].empty());

    // five-slot mode runs out of room
    Plan s = plan(M5x2, { Item::mut(1), Item::mut(2), Item::mut(3), Item::mut(4), Item::mut(5), Item::mut(6) });
    assert(s.words.size() == 5 && s.picks[5].empty() && s.why[5] == "no free slot");

    // parser: skips the echo of our request and a partial frame, then finds frames split across reads
    Parser ps(M24x2);
    std::vector<uint8_t> stream(r.begin(), r.end());
    stream.push_back(0x55); stream.push_back(0x01);               // junk
    for (int k = 0; k < 3; k++) { auto fr = frame(M24x2, { uint16_t(k), 0x1234 }); stream.insert(stream.end(), fr.begin(), fr.end()); }
    size_t got = 0;
    for (size_t i = 0; i < stream.size(); i += 7) got += ps.feed(stream.data() + i, std::min<size_t>(7, stream.size() - i)).size();
    assert(got == 3 && ps.good == 3);

    // a frame with a broken checksum is dropped
    Parser p2(M5x2);
    auto bf = frame(M5x2, { 1, 2, 3, 4, 5 }); bf[3] ^= 0xFF;
    auto gf = frame(M5x2, { 9, 8, 7, 6, 5 });
    bf.insert(bf.end(), gf.begin(), gf.end());
    auto out = p2.feed(bf.data(), bf.size());
    assert(out.size() == 1 && out[0].lo[0] == 9 && p2.bad == 1);

    // frames whose checksum never matches are never used, however many arrive
    Parser p3(M5x2);
    int n = 0;
    for (int k = 0; k < 30; k++) { auto x = frame(M5x2, { uint16_t(k) }); x[x.size() - 2] ^= 0x5A; n += int(p3.feed(x.data(), x.size()).size()); }
    assert(n == 0 && p3.good == 0 && p3.bad == 30);

    assert(modeForRate(100) == M24x2 && modeForRate(200) == M24x1 && modeForRate(400) == M5x2);
    std::puts("fastlog: all tests passed");
    return 0;
}
