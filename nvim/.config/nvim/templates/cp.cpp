#include <bits/stdc++.h>
using namespace std;
#define int long long
constexpr long long MOD = 1e9 + 7;

long long modpow(long long a, long long b) {
    a %= MOD;
    long long res = 1;
    while (b > 0) {
        if (b & 1)
            res = (res * a) % MOD;
        a = (a * a) % MOD;
        b >>= 1;
    }
    return res;
}

// Inverse modulo MOD (Fermat: MOD is prime); a must not be a multiple of MOD
long long modinv(long long a) {
    return modpow(a, MOD - 2);
}

signed main() {
    ios::sync_with_stdio(false);
    cin.tie(nullptr);
    int t;
    cin >> t;
    while (t--) {
        /*cursor*/
    }
}
