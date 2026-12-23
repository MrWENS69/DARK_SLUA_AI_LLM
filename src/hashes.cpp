#include "hashes.h"

#include <cmath>
#include <cstdint>
#include <vector>

// MD5 is RFC 1321, the SHA functions FIPS 180-4, the keyed form RFC 2104. The constants of the
// SHA-2 functions are, as the standard defines them, the first bits of the fractional parts of
// the square and cube roots of the first primes.

namespace sluaint
{

namespace
{

uint32_t left(uint32_t value, int bits)
{
    return (value << bits) | (value >> (32 - bits));
}

template<typename Word>
Word right(Word value, int bits)
{
    return (value >> bits) | (value << (sizeof(Word) * 8 - bits));
}

// The message, a 1 bit, zeros, and its length in bits: a whole number of blocks.
std::string padded(const std::string& data, size_t block, size_t lengthBytes, bool bigEndian)
{
    std::string out = data;
    out += char(0x80);
    while (out.size() % block != block - lengthBytes)
        out += char(0);
    uint64_t bits = uint64_t(data.size()) * 8;
    for (size_t index = 0; index < lengthBytes; ++index)
    {
        size_t shift = bigEndian ? lengthBytes - 1 - index : index;
        out += char(shift < 8 ? (bits >> (8 * shift)) & 0xff : 0);
    }
    return out;
}

template<typename Word>
Word readBig(const std::string& data, size_t offset)
{
    Word word = 0;
    for (size_t index = 0; index < sizeof(Word); ++index)
        word = (word << 8) | Word(static_cast<unsigned char>(data[offset + index]));
    return word;
}

template<typename Word>
void writeBig(std::string& out, Word word)
{
    for (size_t index = sizeof(Word); index-- > 0;)
        out += char((word >> (8 * index)) & 0xff);
}

std::string md5(const std::string& data)
{
    static const int shifts[4][4] = {{7, 12, 17, 22}, {5, 9, 14, 20}, {4, 11, 16, 23}, {6, 10, 15, 21}};
    uint32_t state[4] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476};
    std::string message = padded(data, 64, 8, false);
    for (size_t block = 0; block < message.size(); block += 64)
    {
        uint32_t words[16];
        for (int index = 0; index < 16; ++index)
        {
            words[index] = 0;
            for (int byte = 3; byte >= 0; --byte)
                words[index] = (words[index] << 8) | static_cast<unsigned char>(message[block + index * 4 + byte]);
        }
        uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
        for (int step = 0; step < 64; ++step)
        {
            uint32_t mixed;
            int word;
            if (step < 16)
                mixed = (b & c) | (~b & d), word = step;
            else if (step < 32)
                mixed = (d & b) | (~d & c), word = (5 * step + 1) % 16;
            else if (step < 48)
                mixed = b ^ c ^ d, word = (3 * step + 5) % 16;
            else
                mixed = c ^ (b | ~d), word = (7 * step) % 16;
            uint32_t constant = uint32_t(std::floor(std::fabs(std::sin(double(step + 1))) * 4294967296.0));
            uint32_t next = b + left(a + mixed + constant + words[word], shifts[step / 16][step % 4]);
            a = d;
            d = c;
            c = b;
            b = next;
        }
        state[0] += a;
        state[1] += b;
        state[2] += c;
        state[3] += d;
    }
    std::string out;
    for (uint32_t word : state)
        for (int byte = 0; byte < 4; ++byte)
            out += char((word >> (8 * byte)) & 0xff);
    return out;
}

std::string sha1(const std::string& data)
{
    uint32_t state[5] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0};
    std::string message = padded(data, 64, 8, true);
    for (size_t block = 0; block < message.size(); block += 64)
    {
        uint32_t words[80];
        for (int index = 0; index < 80; ++index)
            words[index] = index < 16 ? readBig<uint32_t>(message, block + index * 4)
                                      : left(words[index - 3] ^ words[index - 8] ^ words[index - 14] ^ words[index - 16], 1);
        uint32_t a = state[0], b = state[1], c = state[2], d = state[3], e = state[4];
        for (int step = 0; step < 80; ++step)
        {
            uint32_t mixed = step < 20 ? ((b & c) | (~b & d)) + 0x5a827999
                : step < 40            ? (b ^ c ^ d) + 0x6ed9eba1
                : step < 60            ? ((b & c) | (b & d) | (c & d)) + 0x8f1bbcdc
                                       : (b ^ c ^ d) + 0xca62c1d6;
            uint32_t next = left(a, 5) + mixed + e + words[step];
            e = d;
            d = c;
            c = left(b, 30);
            b = a;
            a = next;
        }
        state[0] += a;
        state[1] += b;
        state[2] += c;
        state[3] += d;
        state[4] += e;
    }
    std::string out;
    for (uint32_t word : state)
        writeBig(out, word);
    return out;
}

const uint64_t kSha2Constants[80] = {
    0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc, 0x3956c25bf348b538, 0x59f111f1b605d019,
    0x923f82a4af194f9b, 0xab1c5ed5da6d8118, 0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
    0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694, 0xe49b69c19ef14ad2, 0xefbe4786384f25e3,
    0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65, 0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
    0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4, 0xc6e00bf33da88fc2, 0xd5a79147930aa725,
    0x06ca6351e003826f, 0x142929670a0e6e70, 0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
    0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b, 0xa2bfe8a14cf10364, 0xa81a664bbc423001,
    0xc24b8b70d0f89791, 0xc76c51a30654be30, 0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
    0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8, 0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb,
    0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3, 0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
    0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b, 0xca273eceea26619c, 0xd186b8c721c0c207,
    0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178, 0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
    0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c, 0x4cc5d4becb3e42b6, 0x597f299cfc657e2a,
    0x5fcb6fab3ad6faec, 0x6c44198c4a475817};

// How SHA-256 (32-bit words) and SHA-512 (64-bit words) turn: the rest is the same.
struct Turns
{
    int rounds, sumA[3], sumE[3], small0[3], small1[3];
};
const Turns kTurns32 = {64, {2, 13, 22}, {6, 11, 25}, {7, 18, 3}, {17, 19, 10}};
const Turns kTurns64 = {80, {28, 34, 39}, {14, 18, 41}, {1, 8, 7}, {19, 61, 6}};

template<typename Word>
std::string sha2(const std::string& data, std::vector<Word> state, const Turns& turns, size_t length)
{
    const size_t size = sizeof(Word);
    const size_t blockSize = 16 * size;
    std::string message = padded(data, blockSize, 2 * size, true);
    std::vector<Word> words(turns.rounds);
    for (size_t block = 0; block < message.size(); block += blockSize)
    {
        for (int index = 0; index < turns.rounds; ++index)
        {
            if (index < 16)
            {
                words[index] = readBig<Word>(message, block + index * size);
                continue;
            }
            Word a = words[index - 15], b = words[index - 2];
            Word small0 = right(a, turns.small0[0]) ^ right(a, turns.small0[1]) ^ (a >> turns.small0[2]);
            Word small1 = right(b, turns.small1[0]) ^ right(b, turns.small1[1]) ^ (b >> turns.small1[2]);
            words[index] = words[index - 16] + small0 + words[index - 7] + small1;
        }
        std::vector<Word> v = state;
        for (int step = 0; step < turns.rounds; ++step)
        {
            // the constants of SHA-256 are the high halves of the first ones of SHA-512
            Word constant = Word(kSha2Constants[step] >> (64 - size * 8));
            Word sumE = right(v[4], turns.sumE[0]) ^ right(v[4], turns.sumE[1]) ^ right(v[4], turns.sumE[2]);
            Word sumA = right(v[0], turns.sumA[0]) ^ right(v[0], turns.sumA[1]) ^ right(v[0], turns.sumA[2]);
            Word first = v[7] + sumE + ((v[4] & v[5]) ^ (~v[4] & v[6])) + constant + words[step];
            Word second = sumA + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
            v = {Word(first + second), v[0], v[1], v[2], Word(v[3] + first), v[4], v[5], v[6]};
        }
        for (size_t index = 0; index < state.size(); ++index)
            state[index] += v[index];
    }
    std::string out;
    for (Word word : state)
        writeBig(out, word);
    return out.substr(0, length);
}

} // namespace

std::string digest(const std::string& algorithm, const std::string& data)
{
    if (algorithm == "md5")
        return md5(data);
    if (algorithm == "sha1")
        return sha1(data);
    if (algorithm == "sha224")
        return sha2<uint32_t>(
            data, {0xc1059ed8, 0x367cd507, 0x3070dd17, 0xf70e5939, 0xffc00b31, 0x68581511, 0x64f98fa7, 0xbefa4fa4}, kTurns32, 28);
    if (algorithm == "sha256")
        return sha2<uint32_t>(
            data, {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19}, kTurns32, 32);
    if (algorithm == "sha384")
        return sha2<uint64_t>(data,
            {0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939, 0x67332667ffc00b31, 0x8eb44a8768581511,
                0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4},
            kTurns64, 48);
    if (algorithm == "sha512")
        return sha2<uint64_t>(data,
            {0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1, 0x510e527fade682d1, 0x9b05688c2b3e6c1f,
                0x1f83d9abfb41bd6b, 0x5be0cd19137e2179},
            kTurns64, 64);
    return "";
}

std::string keyedDigest(const std::string& algorithm, std::string key, const std::string& message)
{
    size_t block = algorithm == "sha384" || algorithm == "sha512" ? 128 : 64;
    if (digest(algorithm, "").empty())
        return "";
    if (key.size() > block)
        key = digest(algorithm, key);
    key.resize(block, '\0');
    std::string inner = key, outer = key;
    for (size_t index = 0; index < block; ++index)
    {
        inner[index] = char(inner[index] ^ 0x36);
        outer[index] = char(outer[index] ^ 0x5c);
    }
    return digest(algorithm, outer + digest(algorithm, inner + message));
}

} // namespace sluaint
