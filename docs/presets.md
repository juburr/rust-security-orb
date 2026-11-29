# Dependency Graph Presets

<!-- Generated from src/scripts/lib/tree_presets.json by tests/presets_doc.sh: edit the catalog, then run
     bash tests/presets_doc.sh > docs/presets.md -->

A preset is a set of named rules that [`tree_forbid`](../README.md#rust-securitytree_forbid) checks against the dependency graph `cargo tree` resolves, besides its own `forbidden_packages` and `forbidden_features`. Each rule has an ID, which the log, the JSON report, JUnit and the run record name, a reason, and a fix. `preset_tier: standard` checks the standard rules; `strict` adds the strict ones. A violation you accept goes in `preset_waivers`, by rule ID, with its reason (see [Check a FIPS 140 Build's Cryptography](../README.md#check-a-fips-140-builds-cryptography)).

A preset checks which crates and features a build links, not how the program uses them. Passing is evidence for an assessment, not a FIPS 140 validation.

| Preset | Title | Revision | Rules (standard) | Rules (strict) |
| --- | --- | --- | --- | --- |
| [`fips-aws-lc`](#fips-aws-lc) | FIPS 140 with AWS-LC | 1 | 11 | 18 |
| [`fips-openssl`](#fips-openssl) | FIPS 140 with OpenSSL | 1 | 9 | 16 |

## fips-aws-lc

**FIPS 140 with AWS-LC**, revision 1.

For builds whose cryptography comes from AWS-LC's FIPS module, through aws-lc-rs with its fips feature, usually as rustls's crypto provider. Forbids the other cryptographic libraries and rustls providers, and requires the FIPS build of aws-lc-rs and rustls wherever they are linked.

What passing doesn't show:

- A dependency graph shows what is linked, not how it is used: it can't tell whether the program selects the FIPS provider at run time (rustls::crypto::default_fips_provider()), or whether a crate it permits is used for a security purpose.
- With aws-lc-rs's fips feature, aws-lc-sys (AWS-LC's non-FIPS build) can stay in the graph beside aws-lc-fips-sys, so this preset doesn't forbid it. Inspect the shipped binary to confirm which module it links.
- Passing is evidence for an assessment, not a FIPS 140 validation of the build.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring` or `boring-sys`. |
| [`FIPS-BACKEND-RUSTCRYPTO-PROVIDER`](#fips-backend-rustcrypto-provider) | Forbids `rustls-rustcrypto`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys` or `libsodium-sys-stable`. |
| [`FIPS-BACKEND-ORION`](#fips-backend-orion) | Forbids `orion`. |
| [`FIPS-BACKEND-MBEDTLS`](#fips-backend-mbedtls) | Forbids `mbedtls` or `mbedtls-sys-auto`. |
| [`FIPS-OPENSSL-VENDORED`](#fips-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-BACKEND-OPENSSL`](#fips-backend-openssl) | Forbids `openssl` or `openssl-sys`. |
| [`FIPS-BACKEND-NATIVE-TLS`](#fips-backend-native-tls) | Forbids `native-tls`. |
| [`FIPS-AWS-LC-RS-FIPS`](#fips-aws-lc-rs-fips) | Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph. |
| [`FIPS-RUSTLS-FIPS`](#fips-rustls-fips) | Requires feature `fips` of `rustls`, wherever that crate is in the graph. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode` or `des`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box` or `crypto_secretbox`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha2`, `sha3`, `md-5`, `md5`, `blake2`, `blake3`, `ripemd` or `sm3`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt` or `password-hash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p256`, `p384`, `p521`, `k256`, `ed25519-dalek`, `x25519-dalek`, `curve25519-dalek` or `ed448-goldilocks`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`. |

## fips-openssl

**FIPS 140 with OpenSSL**, revision 1.

For builds that use the system's OpenSSL with a FIPS 140-validated provider, through the openssl crate, native-tls (which uses OpenSSL on Linux) or a rustls provider built on OpenSSL. Forbids the other cryptographic libraries and rustls providers, and an OpenSSL compiled into the build.

What passing doesn't show:

- Whether OpenSSL loads its FIPS provider is run-time configuration (openssl.cnf, or the system's FIPS mode), which no dependency graph shows.
- native-tls uses OpenSSL on Linux, but the platform's own TLS library on Windows and macOS. With target all, those targets' dependencies are in the graph too; this preset doesn't judge them.
- Passing is evidence for an assessment, not a FIPS 140 validation of the build.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring` or `boring-sys`. |
| [`FIPS-BACKEND-RUSTCRYPTO-PROVIDER`](#fips-backend-rustcrypto-provider) | Forbids `rustls-rustcrypto`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys` or `libsodium-sys-stable`. |
| [`FIPS-BACKEND-ORION`](#fips-backend-orion) | Forbids `orion`. |
| [`FIPS-BACKEND-MBEDTLS`](#fips-backend-mbedtls) | Forbids `mbedtls` or `mbedtls-sys-auto`. |
| [`FIPS-OPENSSL-VENDORED`](#fips-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-BACKEND-AWS-LC`](#fips-backend-aws-lc) | Forbids `aws-lc-rs`, `aws-lc-sys` or `aws-lc-fips-sys`. |
| [`FIPS-RUSTLS-OPENSSL-PROVIDER`](#fips-rustls-openssl-provider) | Requires `rustls-openssl` whenever `rustls` is in the graph. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode` or `des`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box` or `crypto_secretbox`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha2`, `sha3`, `md-5`, `md5`, `blake2`, `blake3`, `ripemd` or `sm3`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt` or `password-hash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p256`, `p384`, `p521`, `k256`, `ed25519-dalek`, `x25519-dalek`, `curve25519-dalek` or `ed448-goldilocks`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`. |

## Rules

### FIPS-BACKEND-RING

**ring**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ring`.

**Why:** ring implements its own cryptography and is not a FIPS 140-validated module.

**Fix, with `fips-aws-lc`:** Switch the crate that depends on ring (cargo tree -i ring shows which) to its aws-lc-rs backend. For rustls, turn off its default features and enable fips; for crates that configure rustls, enable their aws-lc-rs or fips feature instead of ring.

**Fix, with `fips-openssl`:** Switch the crate that depends on ring (cargo tree -i ring shows which) to an OpenSSL-backed alternative, such as its native-tls feature, or a rustls crypto provider built on OpenSSL.

### FIPS-BACKEND-BORINGSSL

**BoringSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `boring` or `boring-sys`.

**Why:** BoringSSL is a second cryptographic library beside the module this preset selects.

**Fix:** Use the TLS and cryptography of the selected module instead of the crate that pulls BoringSSL in.

### FIPS-BACKEND-RUSTCRYPTO-PROVIDER

**rustls-rustcrypto**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rustls-rustcrypto`.

**Why:** rustls-rustcrypto is a rustls crypto provider built on pure-Rust RustCrypto crates, which are not a FIPS 140-validated module.

**Fix, with `fips-aws-lc`:** Use rustls's aws-lc-rs provider with its fips feature.

**Fix, with `fips-openssl`:** Use a rustls crypto provider built on OpenSSL, or native-tls.

### FIPS-BACKEND-LIBSODIUM

**libsodium**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sodiumoxide`, `libsodium-sys` or `libsodium-sys-stable`.

**Why:** libsodium is not a FIPS 140-validated module, and most of its algorithms aren't FIPS-approved.

**Fix:** Use the equivalent operations of the selected module, with FIPS-approved algorithms.

### FIPS-BACKEND-ORION

**orion**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `orion`.

**Why:** orion implements its own cryptography and is not a FIPS 140-validated module.

**Fix:** Use the equivalent operations of the selected module.

### FIPS-BACKEND-MBEDTLS

**Mbed TLS**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `mbedtls` or `mbedtls-sys-auto`.

**Why:** Mbed TLS is a second cryptographic library beside the module this preset selects.

**Fix:** Use the TLS and cryptography of the selected module instead.

### FIPS-OPENSSL-VENDORED

**OpenSSL compiled into the build**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `openssl-src`.

**Why:** openssl-src compiles OpenSSL from source into the build. A FIPS 140 validation covers a specific build of a module, which an OpenSSL compiled this way is not.

**Fix, with `fips-aws-lc`:** Remove the dependency on OpenSSL (see FIPS-BACKEND-OPENSSL).

**Fix, with `fips-openssl`:** Turn off the vendored feature of openssl or openssl-sys, and of any crate that forwards it (such as native-tls's vendored feature), so the build links the system's OpenSSL.

### FIPS-BACKEND-OPENSSL

**OpenSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `openssl` or `openssl-sys`.

**Why:** OpenSSL is a second cryptographic library beside AWS-LC: with this preset, cryptography comes from AWS-LC's FIPS module only.

**Fix:** Switch the crate that depends on OpenSSL to its rustls (aws-lc-rs) feature. If OpenSSL's FIPS provider is the module you rely on, use the fips-openssl preset instead.

### FIPS-BACKEND-NATIVE-TLS

**native-tls**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `native-tls`.

**Why:** native-tls uses the platform's TLS library (OpenSSL on Linux), not AWS-LC.

**Fix:** Switch the crate that depends on native-tls to its rustls feature, with rustls's fips feature on.

### FIPS-AWS-LC-RS-FIPS

**aws-lc-rs without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph.

**Why:** aws-lc-rs is built without its fips feature, so it uses AWS-LC's non-FIPS build.

**Fix:** Enable aws-lc-rs's fips feature, directly or through the crate that depends on it (for rustls, its fips feature).

### FIPS-RUSTLS-FIPS

**rustls without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `rustls`, wherever that crate is in the graph.

**Why:** rustls is built without its fips feature, so its aws-lc-rs provider isn't the FIPS build.

**Fix:** Enable rustls's fips feature (with its default features off, so ring isn't enabled), and build client and server configurations with rustls::crypto::default_fips_provider().

### FIPS-BACKEND-AWS-LC

**AWS-LC**: standard tier, in [`fips-openssl`](#fips-openssl).

Forbids `aws-lc-rs`, `aws-lc-sys` or `aws-lc-fips-sys`.

**Why:** AWS-LC is a second cryptographic library beside OpenSSL: with this preset, cryptography comes from OpenSSL's FIPS provider only.

**Fix:** Turn off the aws-lc-rs backend of the crate that pulls it in (for rustls, its default features). If AWS-LC's FIPS module is the module you rely on, use the fips-aws-lc preset instead.

### FIPS-RUSTLS-OPENSSL-PROVIDER

**rustls without an OpenSSL provider**: standard tier, in [`fips-openssl`](#fips-openssl).

Requires `rustls-openssl` whenever `rustls` is in the graph.

**Why:** rustls is in the graph, but without a crypto provider built on OpenSSL: its built-in providers, ring and aws-lc-rs, are forbidden here.

**Fix:** Add rustls-openssl and install its provider as the process's default before building any rustls configuration, or use native-tls instead of rustls.

### FIPS-PRIMITIVE-SYMMETRIC

**Pure-Rust block ciphers and their modes**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode` or `des`.

**Why:** A pure-Rust implementation of a cipher or cipher mode, outside the validated module.

**Fix:** Use the cipher from the selected module. If the crate isn't used to protect data, waive the rule with that reason, scoped with via to the crate that uses it.

### FIPS-PRIMITIVE-CHACHA

**ChaCha20, Salsa20 and Poly1305**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box` or `crypto_secretbox`.

**Why:** ChaCha20, Salsa20 and Poly1305 are not FIPS-approved algorithms, and these crates are outside the validated module.

**Fix:** Use an approved algorithm, such as AES-GCM, from the selected module. If the crate isn't used to protect data, waive the rule with that reason, scoped with via to the crate that uses it.

### FIPS-PRIMITIVE-HASH

**Pure-Rust hash functions**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sha1`, `sha2`, `sha3`, `md-5`, `md5`, `blake2`, `blake3`, `ripemd` or `sm3`.

**Why:** A pure-Rust hash function, outside the validated module.

**Fix:** Hash with the selected module for any security purpose. Hashing for something else, such as a cache key or a checksum, doesn't need a validated module: waive the rule with that reason, scoped with via to the crate that does it.

### FIPS-PRIMITIVE-MAC-KDF

**Pure-Rust MACs and key derivation**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`.

**Why:** A pure-Rust MAC or key derivation function, outside the validated module.

**Fix:** Use HMAC, HKDF or PBKDF2 from the selected module.

### FIPS-PRIMITIVE-PASSWORD-HASHING

**Password hashing**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `argon2`, `bcrypt`, `scrypt` or `password-hash`.

**Why:** Argon2, bcrypt and scrypt are not FIPS-approved, and these crates are outside the validated module.

**Fix:** Derive password hashes with PBKDF2 from the selected module.

### FIPS-PRIMITIVE-PUBLIC-KEY

**Pure-Rust public-key cryptography**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rsa`, `dsa`, `ecdsa`, `p256`, `p384`, `p521`, `k256`, `ed25519-dalek`, `x25519-dalek`, `curve25519-dalek` or `ed448-goldilocks`.

**Why:** A pure-Rust implementation of signatures or key agreement, outside the validated module.

**Fix:** Sign, verify and agree on keys with the selected module.

### FIPS-PRIMITIVE-POST-QUANTUM

**Pure-Rust post-quantum cryptography**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`.

**Why:** A pure-Rust implementation of a post-quantum algorithm, outside the validated module.

**Fix:** Use ML-KEM or ML-DSA from the selected module where it offers them.
