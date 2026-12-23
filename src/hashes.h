// The hashes the ll functions compute (ll.MD5String, ll.SHA256String, ll.HMAC...), for the
// test runner: the SLua machine leaves them to the simulator.
#pragma once

#include <string>

namespace sluaint
{

// The digest of data, as raw bytes; empty when the algorithm is not one of md5, sha1, sha224,
// sha256, sha384, sha512.
std::string digest(const std::string& algorithm, const std::string& data);

// The keyed digest (RFC 2104), as raw bytes; empty for an unknown algorithm.
std::string keyedDigest(const std::string& algorithm, std::string key, const std::string& message);

} // namespace sluaint
