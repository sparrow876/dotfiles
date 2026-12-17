#include <bits/stdc++.h>
using namespace std;
#define int long long
using pii = pair<int, int>;
constexpr long long MOD = 1e9 + 7;

template <class T, class... A>
auto vec(size_t n, A... a) {
    if constexpr (sizeof...(a) == 0) return vector<T>(n);
    else if constexpr (sizeof...(a) == 1) return vector<T>(n, T(a...));
    else return vector(n, vec<T>(a...));
}

long long powmod(long long a, long long e, long long m) {
    a %= m;
    if (a < 0) a += m;
    long long r = 1 % m;
    while (e > 0) {
        if (e & 1) r = (__int128)r * a % m;
        a = (__int128)a * a % m;
        e >>= 1;
    }
    return r;
}

long long modinv(long long a) {
    return powmod(a, MOD - 2, MOD);
}

bool isPrime(long long n) {
    if (n < 2) return false;
    for (long long p : {2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37})
        if (n % p == 0) return n == p;
    long long d = n - 1, s = 0;
    while (d % 2 == 0) {
        d /= 2;
        s++;
    }
    for (long long a : {2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37}) {
        long long x = powmod(a, d, n);
        if (x == 1 || x == n - 1) continue;
        bool composite = true;
        for (long long i = 1; i < s; i++) {
            x = (__int128)x * x % n;
            if (x == n - 1) {
                composite = false;
                break;
            }
        }
        if (composite) return false;
    }
    return true;
}

vector<int32_t> spf, primes;

void sieve(int32_t n) {
    spf.assign(n + 1, 0);
    primes.clear();
    for (int32_t i = 2; i <= n; i++) {
        if (spf[i] == 0) {
            spf[i] = i;
            primes.push_back(i);
        }
        for (int32_t p : primes) {
            if (p > spf[i] || (long long)i * p > n) break;
            spf[i * p] = p;
        }
    }
}

vector<pair<long long, long long>> factorize(long long x) {
    vector<pair<long long, long long>> f;
    while (x > 1) {
        long long p = spf[x], e = 0;
        while (x % p == 0) {
            x /= p;
            e++;
        }
        f.push_back({p, e});
    }
    return f;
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
