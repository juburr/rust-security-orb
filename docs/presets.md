# Dependency Graph Presets

<!-- Generated from src/scripts/lib/tree_presets.json by tests/presets_doc.sh: edit the catalog, then run
     bash tests/presets_doc.sh > docs/presets.md -->

A preset is a set of named rules that [`tree_forbid`](../README.md#rust-securitytree_forbid) checks against the dependency graph `cargo tree` resolves, besides its own `forbidden_packages` and `forbidden_features`. Each rule has an ID, which the log, the JSON report, JUnit and the run record name, a reason, and a fix. `preset_tier: standard` checks the standard rules; `strict` adds the strict ones. A violation you accept goes in `preset_waivers`, by rule ID, with its reason, and `for` or `via` to limit it to the packages, versions or dependents you accept (see [Check a FIPS 140 Build's Cryptography](../README.md#check-a-fips-140-builds-cryptography)).

Rule IDs name a family: `FIPS-BACKEND-*` forbid other cryptographic libraries and rustls providers, `FIPS-BUILD-*` require the module's FIPS build, `FIPS-EVIDENCE-*` ask for what the graph can't show, such as which module the build links, `FIPS-AUTH-*` flag clients that authenticate, sign or verify in pure Rust, and `FIPS-PROTOCOL-*` security protocols and formats in pure Rust, all in the standard tier. In the strict tier, `FIPS-FORMAT-*` flag file formats whose encryption most programs never use, and `FIPS-PRIMITIVE-*` forbid algorithms and random number sources outside the module, which are often not a security use.

Each rule has a disposition. Most deny: a violation fails the step until it is fixed or waived. Review rules flag a crate whose use the graph can't judge, such as a database client that runs its pure-Rust password exchange only when a password is configured: they fail the step until it is fixed or a waiver records the decision. Evidence rules say what to show from outside the graph, and a waiver records where that evidence is kept. They warn, and fail the step only with `unresolved_evidence: deny`, which a release gate should set. Where the evidence holds for one version of a package only, the waiver must name that version, so an update asks for it again.

A finding beneath a crate another rule flags is reported as covered by it, not as a violation of its own, only when that rule covers it: every rule covers its own findings, and a rule's covers list names the other rules it settles, such as a client's rule covering the pure-Rust primitives it brings in. A waiver can therefore settle covered primitives. A separate backend such as ring beneath a waived SSH client still requires its own decision. A rule's notes are shown with a violation when the client they name is above it in the graph.

A preset checks the crates and features Cargo resolves. Build dependencies and unused code can appear in the tree. Passing is one piece of evidence for an assessment, not a FIPS 140 validation. Check the graph that ships: one delivered target, `edges: no-dev`, and the release's features.

| Preset | Title | Revision | Rules (standard) | Rules (strict) |
| --- | --- | --- | --- | --- |
| [`fips-aws-lc`](#fips-aws-lc) | FIPS 140 dependency hygiene, AWS-LC | 4 | 47 | 58 |
| [`fips-openssl`](#fips-openssl) | FIPS 140 dependency hygiene, OpenSSL | 4 | 41 | 52 |

## fips-aws-lc

**FIPS 140 dependency hygiene, AWS-LC**, revision 4.

Dependency hygiene for builds whose cryptography comes from AWS-LC's FIPS module, through aws-lc-rs with its fips feature, usually as rustls's crypto provider, or through the openssl crate with its aws-lc-fips feature. The standard tier forbids other cryptographic libraries and rustls providers, requires the FIPS builds of aws-lc-rs and rustls, flags well-known clients that authenticate, sign or encrypt with pure-Rust code, and lists the evidence the graph can't give. The strict tier also forbids cryptographic primitives and random number sources outside the module, and flags file formats whose encryption most programs never use.

What passing doesn't show:

- Cargo resolves a graph that can include build tools and unused code. It can't tell whether the program selects the FIPS provider at run time, or whether a crate it permits is used for a security purpose. Check aws_lc_rs::try_fips_mode() and ClientConfig::fips() or ServerConfig::fips() at startup.
- A certificate covers one exact module version, built as its security policy says, such as AWS-LC FIPS 4.0.0 (#5596). Which module the build links is decided when it is built, not by the graph: FIPS-EVIDENCE-AWS-LC-MODULE says what to show.
- With aws-lc-rs's fips feature, aws-lc-sys (AWS-LC's non-FIPS build) can stay in the graph beside aws-lc-fips-sys, so this preset accepts it beneath aws-lc-rs and openssl-sys, and flags it only beneath anything else (FIPS-BACKEND-AWS-LC-SYS). Inspect the shipped binary to confirm which module it links.
- native-tls is accepted when the openssl crate it uses is built on AWS-LC's FIPS module, which is so on Linux only: on Windows and Apple platforms it uses the platform's own TLS library. With target all, its Linux dependencies can make it pass for those targets too, so check each delivered target on its own.
- C libraries that -sys crates link, such as libpq, librdkafka, libssh2 and libcurl, do their own cryptography with whatever backend they were built with: the graph shows only their -sys crates and features.
- The preset names the rustls providers and cryptographic libraries it knows; the lists can't be complete. Check the actual provider identity at runtime. ClientConfig::fips() reports configuration status and cannot identify the selected module.
- Passing is one piece of evidence for an assessment, not a FIPS 140 validation of the build. Run it on the graph that ships: one delivered target, edges: no-dev, and the release's features.
- A graph without the selected module can pass. Even unresolved_evidence set to deny only applies to evidence requests the graph triggers. Require the expected provider in the release's normal dependencies and check the shipped artifact separately.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring`, `boring-sys`, `tokio-boring`, `hyper-boring`, `boring2`, `boring-sys2`, `tokio-boring2`, `btls`, `btls-sys`, `tokio-btls`, `rama-boring`, `rama-boring-sys`, `rama-boring-tokio`, `rboring-sys`, `boring-sys-imp`, `boringssl-src`, `bssl-sys`, `bssl-cmake-sys`, `bssl-crypto` or `mundane`. |
| [`FIPS-BACKEND-OPENSSL`](#fips-backend-openssl) | Forbids `openssl`, `openssl-sys`, `ossl`, `ossl-sys`, `native-ossl`, `native-ossl-sys`, `variant-ssl` or `variant-ssl-sys`. Accepted where `openssl-sys` has feature `aws-lc-fips`, with `openssl-sys` itself directly beneath `openssl`, `native-tls`, `tokio-openssl` or `hyper-openssl`. |
| [`FIPS-BACKEND-NATIVE-TLS`](#fips-backend-native-tls) | Forbids `native-tls`. Accepted where `openssl-sys` has feature `aws-lc-fips`. |
| [`FIPS-BACKEND-AWS-LC-SYS`](#fips-backend-aws-lc-sys) | Flags `aws-lc-sys` for review. Accepted directly beneath `aws-lc-rs` or `openssl-sys`. |
| [`FIPS-BACKEND-RUSTLS-PROVIDERS`](#fips-backend-rustls-providers) | Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-mbedpki-provider`, `boring-rustls-provider`, `botan-crypto-provider`, `rustls-pure`, `rustls-scytale`, `rustls-wolfcrypt-provider`, `rustls-ccm`, `rind-rustls`, `rustls-provider-libcrux-pq`, `rustls-provider-rustcrypto-pq`, `rustls-provider-graviola-pq`, `rustls-graviola-quic`, `rustls-rustcrypto-azul`, `rustls-pq-rustcrypto`, `ps-rustcrypto`, `oxitls-rustcrypto-provider`, `oxitls-adapter-rustls-rustcrypto`, `ic-rustls`, `ferritls-rustls`, `rscrypto-rustls`, `glomar-rustls`, `cryptography-rustls`, `moirai-crypto` or `cf-gears-rustls-corecrypto-provider`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable`, `dryoc`, `libsodium-rs`, `ssh-libsodium`, `alkali`, `rust_sodium`, `rust_sodium-sys`, `exonum_libsodium-sys`, `halite-sys`, `libsodium-ffi` or `sodium-sys`. |
| [`FIPS-BACKEND-OTHER`](#fips-backend-other) | Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `wolfssl-wolfcrypt`, `wolfcrypt`, `wolfcrypt-rs`, `wolfcrypt-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys`, `cryptoxide`, `libcrux`, `libcrux-*`, `scytale`, `rust-crypto`, `mbedtls-rs`, `mbedtls-rs-sys`, `mbedtls-platform-support`, `psa-crypto`, `psa-crypto-sys`, `botan-src`, `wolf-crypto-sys`, `graviola`, `rind`, `superboring`, `symcrypt`, `symcrypt-sys`, `evercrypt`, `evercrypt-sys`, `hacl-star`, `hacl-star-sys`, `gcrypt`, `libgcrypt-sys`, `gnutls`, `gnutls-sys`, `nss-gk-api`, `bearssl-sys`, `tongsuo-src`, `tink-core`, `tink-aead`, `tink-mac`, `tink-prf`, `tink-daead`, `tink-signature`, `tink-streaming-aead`, `tink-hybrid`, `crypto2` or `cryptography-rs`. |
| [`FIPS-BACKEND-SQLCIPHER`](#fips-backend-sqlcipher) | Flags feature `sqlcipher` of `libsqlite3-sys`, feature `bundled-sqlcipher` of `libsqlite3-sys` for review. |
| [`FIPS-BUILD-AWS-LC-RS`](#fips-build-aws-lc-rs) | Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph. |
| [`FIPS-BUILD-AWS-LC-NON-FIPS`](#fips-build-aws-lc-non-fips) | Forbids feature `non-fips` of `aws-lc-rs`. |
| [`FIPS-BUILD-RUSTLS`](#fips-build-rustls) | Requires feature `fips` of `rustls`, wherever that crate is in the graph at versions `<0.24.0-0`. |
| [`FIPS-BUILD-RUSTLS-AWS-LC-PROVIDER`](#fips-build-rustls-aws-lc-provider) | Requires a direct dependency from `rustls-aws-lc-rs` to every version and feature context of `rustls` at versions `>=0.24.0-0`. |
| [`FIPS-BUILD-RUSTLS-AWS-LC-RS`](#fips-build-rustls-aws-lc-rs) | Requires feature `fips` of `rustls-aws-lc-rs`, wherever that crate is in the graph. |
| [`FIPS-EVIDENCE-AWS-LC-MODULE`](#fips-evidence-aws-lc-module) | Asks for evidence whenever `aws-lc-fips-sys` is in the graph; fails the step only with `unresolved_evidence: deny`. A waiver must name the version: `FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@VERSION: reason`. |
| [`FIPS-BUILD-OPENSSL-VENDORED`](#fips-build-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-AUTH-POSTGRES-SCRAM`](#fips-auth-postgres-scram) | Flags `postgres-protocol` or `sqlx-postgres` for review. |
| [`FIPS-AUTH-MYSQL`](#fips-auth-mysql) | Flags `mysql_common` or `sqlx-mysql` for review. |
| [`FIPS-AUTH-MONGODB`](#fips-auth-mongodb) | Flags `mongodb` for review. |
| [`FIPS-AUTH-NATS-NKEYS`](#fips-auth-nats-nkeys) | Forbids `nkeys`. |
| [`FIPS-AUTH-AWS-SIGV4`](#fips-auth-aws-sigv4) | Flags `aws-sigv4` for review. Accepted where `aws-sigv4` has feature `aws-lc-rs-fips`. |
| [`FIPS-AUTH-CLOUD-SIGNING`](#fips-auth-cloud-signing) | Flags `rust-s3`, `rusty-s3`, `minio`, `rusoto_signature`, `aws-sign-v4`, `google-cloud-auth` or `azure_messaging_eventhubs` for review. Accepted where `rusty-s3` has feature `aws-lc-rs`. |
| [`FIPS-AUTH-CLOUD-SIGNING-FEATURES`](#fips-auth-cloud-signing-features) | Flags feature `hmac_rust` of `azure_core`, feature `external-account` of `gcloud-auth`, feature `credentials-login` of `aws-config` for review. |
| [`FIPS-AUTH-REQSIGN`](#fips-auth-reqsign) | Forbids `reqsign`, `reqsign-core` or `reqsign-crypto-rustcrypto` at versions `<0.17.0-0` or `>=1.0.0-0, <4.0.0-0`. |
| [`FIPS-AUTH-NTLM-KERBEROS`](#fips-auth-ntlm-kerberos) | Forbids `winauth`, `sspi`, `picky-krb` or `kerberos_crypto`. |
| [`FIPS-AUTH-JWT-RUST-CRYPTO`](#fips-auth-jwt-rust-crypto) | Forbids feature `rust_crypto` of `jsonwebtoken`. |
| [`FIPS-AUTH-JWT-SIMPLE`](#fips-auth-jwt-simple) | Forbids `jwt-simple`. |
| [`FIPS-AUTH-TOKENS`](#fips-auth-tokens) | Forbids `jwt`, `jwt-compact`, `snowflake-jwt`, `biscuit-auth`, `pasetors`, `rusty_paseto`, `itsdangerous` or `oauth1-request`. |
| [`FIPS-AUTH-TOKEN-FEATURES`](#fips-auth-token-features) | Forbids feature `*-rustcrypto` of `josekit`, feature `ed25519-dalek` of `josekit`, feature `x25519-dalek` of `josekit`, feature `ed448-goldilocks-plus` of `josekit`, feature `x448-goldilocks-plus` of `josekit`, feature `rustcrypto` of `fernet`, feature `key-pair-auth` of `snowflake-connector-rs`, feature `request-state` of `rmcp`. |
| [`FIPS-AUTH-ONE-TIME-PASSWORDS`](#fips-auth-one-time-passwords) | Forbids `totp-rs`, `totp-lite`, `google-authenticator`, `slauth` or `libreauth`. |
| [`FIPS-AUTH-OIDC`](#fips-auth-oidc) | Flags `openidconnect` for review. |
| [`FIPS-AUTH-WEBAUTHN`](#fips-auth-webauthn) | Flags `webauthn-rs-core` at versions `>=0.6` for review. |
| [`FIPS-AUTH-ARTIFACT-SIGNATURES`](#fips-auth-artifact-signatures) | Forbids `minisign-verify`, `minisign`, `zipsign-api` or `sigstore`. |
| [`FIPS-AUTH-DKIM`](#fips-auth-dkim) | Forbids feature `dkim` of `lettre`, feature `rust-crypto` of `mail-auth`. |
| [`FIPS-AUTH-SASL`](#fips-auth-sasl) | Flags feature `scram-sha-1` of `rsasl`, feature `scram-sha-2` of `rsasl`, feature `scram` of `fe2o3-amqp`, feature `cram-md5` of `mail-send`, feature `digest-md5` of `mail-send` for review. |
| [`FIPS-PROTOCOL-SSH`](#fips-protocol-ssh) | Forbids `russh`, `thrussh`, `russh-keys`, `thrussh-keys` or `makiko`. |
| [`FIPS-PROTOCOL-SSH-KEYS`](#fips-protocol-ssh-keys) | Flags feature `rsa` of `ssh-key`, feature `dsa` of `ssh-key`, feature `ed25519` of `ssh-key`, feature `p256` of `ssh-key`, feature `p384` of `ssh-key`, feature `p521` of `ssh-key`, feature `mldsa` of `ssh-key`, feature `encryption` of `ssh-key`, feature `ppk` of `ssh-key` for review. |
| [`FIPS-PROTOCOL-OPENPGP`](#fips-protocol-openpgp) | Forbids `pgp`. |
| [`FIPS-PROTOCOL-OPENPGP-SEQUOIA`](#fips-protocol-openpgp-sequoia) | Forbids feature `crypto-nettle` of `sequoia-openpgp`, feature `crypto-rust` of `sequoia-openpgp`, feature `crypto-botan` of `sequoia-openpgp`, feature `crypto-botan2` of `sequoia-openpgp`, feature `crypto-cng` of `sequoia-openpgp`. |
| [`FIPS-PROTOCOL-AGE`](#fips-protocol-age) | Forbids `age` or `age-core`. |
| [`FIPS-PROTOCOL-NOISE`](#fips-protocol-noise) | Forbids feature `default-resolver` of `snow`, feature `ring` of `snow`. |
| [`FIPS-PROTOCOL-WIREGUARD`](#fips-protocol-wireguard) | Forbids `boringtun`, `boringtun-easytier`, `defguard_boringtun` or `gotatun`. |
| [`FIPS-PROTOCOL-WEBRTC`](#fips-protocol-webrtc) | Forbids `webrtc-dtls`, `dtls`, `webrtc-srtp`, `rtc-crypto` or `str0m-rust-crypto`. |
| [`FIPS-PROTOCOL-E2E-ENCRYPTION`](#fips-protocol-e2e-encryption) | Forbids `vodozemac`, `matrix-sdk-crypto`, `olm-sys`, `openmls_rust_crypto`, `openmls_basic_credential` or `mls-rs-crypto-rustcrypto`. |
| [`FIPS-PROTOCOL-SECRET-SERVICE`](#fips-protocol-secret-service) | Flags feature `crypto-rust` of `secret-service`, feature `crypto-openssl` of `secret-service`, feature `crypto-rust` of `dbus-secret-service`, feature `crypto-openssl` of `dbus-secret-service`, feature `native_crypto` of `oo7`, feature `openssl_crypto` of `oo7` for review. |
| [`FIPS-PROTOCOL-PKCS12`](#fips-protocol-pkcs12) | Flags `p12-keystore` or `p12` for review. |
| [`FIPS-PROTOCOL-COOKIES`](#fips-protocol-cookies) | Forbids feature `private` of `cookie`, feature `signed` of `cookie`. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-FORMAT-ARCHIVES`](#fips-format-archives) | Flags feature `aes-crypto` of `zip`, feature `aes256` of `sevenz-rust2`, feature `aes256` of `sevenz-rust` for review. |
| [`FIPS-FORMAT-DOCUMENTS`](#fips-format-documents) | Flags `lopdf`, `pdf_oxide`, `office-crypto`, `umya-spreadsheet`, `iceberg` or `turso_core` for review. |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2`, `rc4`, `ecb`, `cts`, `cfb8`, `block-modes`, `aes-soft`, `aesni`, `aes-ctr`, `libaes`, `soft-aes`, `aegis`, `ascon-aead`, `xaes-256-gcm`, `deoxys`, `mgm`, `fpe`, `aria`, `belt-block`, `cast6`, `gift-cipher`, `idea`, `kuznyechik`, `magma`, `rc5`, `rc6`, `serpent`, `speck-cipher`, `threefish` or `xtea`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box`, `crypto_secretbox`, `c2-chacha`, `chacha`, `chacha20-poly1305`, `chacha20-poly1305-aead`, `hc-256` or `rabbit`. |
| [`FIPS-PRIMITIVE-RANDOM`](#fips-primitive-random) | Forbids `getrandom`, `rand_chacha`, `rand_hc`, `rand_os`, `rand_jitter`, `rdrand` or `hmac-drbg`. |
| [`FIPS-PRIMITIVE-RSCRYPTO`](#fips-primitive-rscrypto) | Forbids feature `aegis256` of `rscrypto`, feature `aes-gcm` of `rscrypto`, feature `aes-gcm-siv` of `rscrypto`, feature `aes-siv` of `rscrypto`, feature `argon2` of `rscrypto`, feature `ascon-aead` of `rscrypto`, feature `ascon-hash` of `rscrypto`, feature `blake2b` of `rscrypto`, feature `blake2s` of `rscrypto`, feature `blake3` of `rscrypto`, feature `chacha20-rng` of `rscrypto`, feature `chacha20poly1305` of `rscrypto`, feature `ecdsa-p256` of `rscrypto`, feature `ecdsa-p384` of `rscrypto`, feature `ed25519` of `rscrypto`, feature `hkdf` of `rscrypto`, feature `hmac` of `rscrypto`, feature `hmac-sha3` of `rscrypto`, feature `hpke` of `rscrypto`, feature `kmac` of `rscrypto`, feature `ml-dsa` of `rscrypto`, feature `ml-kem` of `rscrypto`, feature `os-entropy` of `rscrypto`, feature `p256-ecdh` of `rscrypto`, feature `p384-ecdh` of `rscrypto`, feature `pbkdf2` of `rscrypto`, feature `poly1305` of `rscrypto`, feature `rsa` of `rscrypto`, feature `scrypt` of `rscrypto`, feature `sha2` of `rscrypto`, feature `sha3` of `rscrypto`, feature `slh-dsa` of `rscrypto`, feature `websocket-sha1` of `rscrypto`, feature `x-wing` of `rscrypto`, feature `x25519` of `rscrypto`, feature `xchacha20poly1305` of `rscrypto`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger`, `streebog`, `sha-1`, `sha1-checked`, `sha1collisiondetection`, `sha1dc`, `sha1-asm`, `sha2-asm`, `sha2-const`, `sha2-const-stable`, `sha3-asm`, `keccak`, `keccak-asm`, `keccak-const`, `tiny-keccak`, `shake`, `cshake`, `k12`, `blake2b_simd`, `blake2s_simd`, `blake2-rfc`, `blake2b-rs`, `ascon-hash`, `belt-hash`, `fsb`, `gost94`, `groestl`, `jh`, `md2`, `shabal`, `skein` or `bitcoin_hashes`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf`, `pbkdf2`, `hmac-sha256`, `hmac-sha512`, `hmac-sha1-compact`, `pmac`, `cbc-mac`, `concat-kdf`, `kbkdf`, `ansi-x963-kdf` or `one-step-kdf`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt`, `balloon-hash`, `rust-argon2`, `argon2rs`, `bcrypt-pbkdf`, `yescrypt`, `sha-crypt` or `pwhash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448`, `cx448`, `p192`, `bp256`, `bp384`, `secp256k1`, `secp256k1-sys`, `libsecp256k1`, `curve25519-dalek-ng`, `ed25519-consensus`, `ed25519-zebra`, `schnorrkel`, `minimal-ed448`, `hpke`, `blst`, `bls12_381`, `opaque-ke`, `voprf`, `spake2` or `srp`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto`, `pqcrypto-*`, `fips203`, `fips204`, `fips205`, `x-wing`, `fn-dsa`, `fn-dsa-*`, `pqc_kyber`, `safe_pqc_kyber`, `pqc_kyber_kyberslash`, `kyberlib`, `pqc_dilithium`, `crystals-dilithium`, `classic-mceliece-rust`, `frodo-kem`, `frodo-kem-rs`, `hbs-lms`, `hqc-kem` or `sntrup-kem`. Excludes `pqcrypto-traits`. |

## fips-openssl

**FIPS 140 dependency hygiene, OpenSSL**, revision 4.

Dependency hygiene for builds that use the system's OpenSSL with its FIPS provider, through the openssl crate, native-tls (which uses OpenSSL on Linux) or rustls with the rustls-openssl provider. The standard tier forbids other cryptographic libraries and rustls providers and an OpenSSL compiled into the build, requires an OpenSSL provider wherever rustls is linked, flags well-known clients that authenticate, sign or encrypt with pure-Rust code, and lists the evidence the graph can't give. The strict tier also forbids cryptographic primitives and random number sources outside the module, and flags file formats whose encryption most programs never use.

What passing doesn't show:

- Whether OpenSSL loads a validated FIPS provider is decided when the system is installed and the program runs, which no dependency graph shows: FIPS-EVIDENCE-OPENSSL-PROVIDER says what to show.
- native-tls uses OpenSSL on Linux, but the platform's own TLS library on Windows and Apple platforms. With target all, those targets' dependencies are in the graph too; this preset doesn't judge them.
- C libraries that -sys crates link, such as libpq, librdkafka, libssh2 and libcurl, do their cryptography with whatever backend they were built with, often but not always the system's OpenSSL (libcurl and libssh2 support others): check the built library's linkage.
- The preset names the rustls providers and cryptographic libraries it knows; the lists can't be complete. Check the actual provider identity at runtime. ClientConfig::fips() reports configuration status and cannot identify the selected module.
- Passing is one piece of evidence for an assessment, not a FIPS 140 validation of the build. Run it on the graph that ships: one delivered target, edges: no-dev, and the release's features.
- A graph without the selected module can pass. Even unresolved_evidence set to deny only applies to evidence requests the graph triggers. Require the expected provider in the release's normal dependencies and check the shipped artifact separately.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring`, `boring-sys`, `tokio-boring`, `hyper-boring`, `boring2`, `boring-sys2`, `tokio-boring2`, `btls`, `btls-sys`, `tokio-btls`, `rama-boring`, `rama-boring-sys`, `rama-boring-tokio`, `rboring-sys`, `boring-sys-imp`, `boringssl-src`, `bssl-sys`, `bssl-cmake-sys`, `bssl-crypto` or `mundane`. |
| [`FIPS-BACKEND-AWS-LC`](#fips-backend-aws-lc) | Forbids `aws-lc-rs`, `aws-lc-sys` or `aws-lc-fips-sys`. |
| [`FIPS-BACKEND-RUSTLS-PROVIDERS`](#fips-backend-rustls-providers) | Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-mbedpki-provider`, `boring-rustls-provider`, `botan-crypto-provider`, `rustls-pure`, `rustls-scytale`, `rustls-wolfcrypt-provider`, `rustls-ccm`, `rind-rustls`, `rustls-provider-libcrux-pq`, `rustls-provider-rustcrypto-pq`, `rustls-provider-graviola-pq`, `rustls-graviola-quic`, `rustls-rustcrypto-azul`, `rustls-pq-rustcrypto`, `ps-rustcrypto`, `oxitls-rustcrypto-provider`, `oxitls-adapter-rustls-rustcrypto`, `ic-rustls`, `ferritls-rustls`, `rscrypto-rustls`, `glomar-rustls`, `cryptography-rustls`, `moirai-crypto` or `cf-gears-rustls-corecrypto-provider`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable`, `dryoc`, `libsodium-rs`, `ssh-libsodium`, `alkali`, `rust_sodium`, `rust_sodium-sys`, `exonum_libsodium-sys`, `halite-sys`, `libsodium-ffi` or `sodium-sys`. |
| [`FIPS-BACKEND-OTHER`](#fips-backend-other) | Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `wolfssl-wolfcrypt`, `wolfcrypt`, `wolfcrypt-rs`, `wolfcrypt-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys`, `cryptoxide`, `libcrux`, `libcrux-*`, `scytale`, `rust-crypto`, `mbedtls-rs`, `mbedtls-rs-sys`, `mbedtls-platform-support`, `psa-crypto`, `psa-crypto-sys`, `botan-src`, `wolf-crypto-sys`, `graviola`, `rind`, `superboring`, `symcrypt`, `symcrypt-sys`, `evercrypt`, `evercrypt-sys`, `hacl-star`, `hacl-star-sys`, `gcrypt`, `libgcrypt-sys`, `gnutls`, `gnutls-sys`, `nss-gk-api`, `bearssl-sys`, `tongsuo-src`, `tink-core`, `tink-aead`, `tink-mac`, `tink-prf`, `tink-daead`, `tink-signature`, `tink-streaming-aead`, `tink-hybrid`, `crypto2` or `cryptography-rs`. |
| [`FIPS-BACKEND-SQLCIPHER`](#fips-backend-sqlcipher) | Flags feature `sqlcipher` of `libsqlite3-sys`, feature `bundled-sqlcipher` of `libsqlite3-sys` for review. |
| [`FIPS-BUILD-OPENSSL-VENDORED`](#fips-build-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-EVIDENCE-OPENSSL-PROVIDER`](#fips-evidence-openssl-provider) | Asks for evidence whenever `openssl-sys`, `ossl`, `native-ossl-sys`, `variant-ssl-sys` or `ossl-sys` is in the graph; fails the step only with `unresolved_evidence: deny`. |
| [`FIPS-BUILD-RUSTLS-OPENSSL-PROVIDER`](#fips-build-rustls-openssl-provider) | Requires a direct dependency from `rustls-openssl` to every version and feature context of `rustls`. |
| [`FIPS-AUTH-POSTGRES-SCRAM`](#fips-auth-postgres-scram) | Flags `postgres-protocol` or `sqlx-postgres` for review. |
| [`FIPS-AUTH-MYSQL`](#fips-auth-mysql) | Flags `mysql_common` or `sqlx-mysql` for review. |
| [`FIPS-AUTH-MONGODB`](#fips-auth-mongodb) | Flags `mongodb` for review. |
| [`FIPS-AUTH-NATS-NKEYS`](#fips-auth-nats-nkeys) | Forbids `nkeys`. |
| [`FIPS-AUTH-AWS-SIGV4`](#fips-auth-aws-sigv4) | Flags `aws-sigv4` for review. Accepted where `aws-sigv4` has feature `aws-lc-rs-fips`. |
| [`FIPS-AUTH-CLOUD-SIGNING`](#fips-auth-cloud-signing) | Flags `rust-s3`, `rusty-s3`, `minio`, `rusoto_signature`, `aws-sign-v4`, `google-cloud-auth` or `azure_messaging_eventhubs` for review. Accepted where `rusty-s3` has feature `aws-lc-rs`. |
| [`FIPS-AUTH-CLOUD-SIGNING-FEATURES`](#fips-auth-cloud-signing-features) | Flags feature `hmac_rust` of `azure_core`, feature `external-account` of `gcloud-auth`, feature `credentials-login` of `aws-config` for review. |
| [`FIPS-AUTH-REQSIGN`](#fips-auth-reqsign) | Forbids `reqsign`, `reqsign-core` or `reqsign-crypto-rustcrypto` at versions `<0.17.0-0` or `>=1.0.0-0, <4.0.0-0`. |
| [`FIPS-AUTH-NTLM-KERBEROS`](#fips-auth-ntlm-kerberos) | Forbids `winauth`, `sspi`, `picky-krb` or `kerberos_crypto`. |
| [`FIPS-AUTH-JWT-RUST-CRYPTO`](#fips-auth-jwt-rust-crypto) | Forbids feature `rust_crypto` of `jsonwebtoken`. |
| [`FIPS-AUTH-JWT-SIMPLE`](#fips-auth-jwt-simple) | Forbids `jwt-simple`. |
| [`FIPS-AUTH-TOKENS`](#fips-auth-tokens) | Forbids `jwt`, `jwt-compact`, `snowflake-jwt`, `biscuit-auth`, `pasetors`, `rusty_paseto`, `itsdangerous` or `oauth1-request`. |
| [`FIPS-AUTH-TOKEN-FEATURES`](#fips-auth-token-features) | Forbids feature `*-rustcrypto` of `josekit`, feature `ed25519-dalek` of `josekit`, feature `x25519-dalek` of `josekit`, feature `ed448-goldilocks-plus` of `josekit`, feature `x448-goldilocks-plus` of `josekit`, feature `rustcrypto` of `fernet`, feature `key-pair-auth` of `snowflake-connector-rs`, feature `request-state` of `rmcp`. |
| [`FIPS-AUTH-ONE-TIME-PASSWORDS`](#fips-auth-one-time-passwords) | Forbids `totp-rs`, `totp-lite`, `google-authenticator`, `slauth` or `libreauth`. |
| [`FIPS-AUTH-OIDC`](#fips-auth-oidc) | Flags `openidconnect` for review. |
| [`FIPS-AUTH-WEBAUTHN`](#fips-auth-webauthn) | Flags `webauthn-rs-core` at versions `>=0.6` for review. |
| [`FIPS-AUTH-ARTIFACT-SIGNATURES`](#fips-auth-artifact-signatures) | Forbids `minisign-verify`, `minisign`, `zipsign-api` or `sigstore`. |
| [`FIPS-AUTH-DKIM`](#fips-auth-dkim) | Forbids feature `dkim` of `lettre`, feature `rust-crypto` of `mail-auth`. |
| [`FIPS-AUTH-SASL`](#fips-auth-sasl) | Flags feature `scram-sha-1` of `rsasl`, feature `scram-sha-2` of `rsasl`, feature `scram` of `fe2o3-amqp`, feature `cram-md5` of `mail-send`, feature `digest-md5` of `mail-send` for review. |
| [`FIPS-PROTOCOL-SSH`](#fips-protocol-ssh) | Forbids `russh`, `thrussh`, `russh-keys`, `thrussh-keys` or `makiko`. |
| [`FIPS-PROTOCOL-SSH-KEYS`](#fips-protocol-ssh-keys) | Flags feature `rsa` of `ssh-key`, feature `dsa` of `ssh-key`, feature `ed25519` of `ssh-key`, feature `p256` of `ssh-key`, feature `p384` of `ssh-key`, feature `p521` of `ssh-key`, feature `mldsa` of `ssh-key`, feature `encryption` of `ssh-key`, feature `ppk` of `ssh-key` for review. |
| [`FIPS-PROTOCOL-OPENPGP`](#fips-protocol-openpgp) | Forbids `pgp`. |
| [`FIPS-PROTOCOL-OPENPGP-SEQUOIA`](#fips-protocol-openpgp-sequoia) | Forbids feature `crypto-nettle` of `sequoia-openpgp`, feature `crypto-rust` of `sequoia-openpgp`, feature `crypto-botan` of `sequoia-openpgp`, feature `crypto-botan2` of `sequoia-openpgp`, feature `crypto-cng` of `sequoia-openpgp`. |
| [`FIPS-PROTOCOL-AGE`](#fips-protocol-age) | Forbids `age` or `age-core`. |
| [`FIPS-PROTOCOL-NOISE`](#fips-protocol-noise) | Forbids feature `default-resolver` of `snow`, feature `ring` of `snow`. |
| [`FIPS-PROTOCOL-WIREGUARD`](#fips-protocol-wireguard) | Forbids `boringtun`, `boringtun-easytier`, `defguard_boringtun` or `gotatun`. |
| [`FIPS-PROTOCOL-WEBRTC`](#fips-protocol-webrtc) | Forbids `webrtc-dtls`, `dtls`, `webrtc-srtp`, `rtc-crypto` or `str0m-rust-crypto`. |
| [`FIPS-PROTOCOL-E2E-ENCRYPTION`](#fips-protocol-e2e-encryption) | Forbids `vodozemac`, `matrix-sdk-crypto`, `olm-sys`, `openmls_rust_crypto`, `openmls_basic_credential` or `mls-rs-crypto-rustcrypto`. |
| [`FIPS-PROTOCOL-SECRET-SERVICE`](#fips-protocol-secret-service) | Flags feature `crypto-rust` of `secret-service`, feature `crypto-openssl` of `secret-service`, feature `crypto-rust` of `dbus-secret-service`, feature `crypto-openssl` of `dbus-secret-service`, feature `native_crypto` of `oo7`, feature `openssl_crypto` of `oo7` for review. |
| [`FIPS-PROTOCOL-PKCS12`](#fips-protocol-pkcs12) | Flags `p12-keystore` or `p12` for review. |
| [`FIPS-PROTOCOL-COOKIES`](#fips-protocol-cookies) | Forbids feature `private` of `cookie`, feature `signed` of `cookie`. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-FORMAT-ARCHIVES`](#fips-format-archives) | Flags feature `aes-crypto` of `zip`, feature `aes256` of `sevenz-rust2`, feature `aes256` of `sevenz-rust` for review. |
| [`FIPS-FORMAT-DOCUMENTS`](#fips-format-documents) | Flags `lopdf`, `pdf_oxide`, `office-crypto`, `umya-spreadsheet`, `iceberg` or `turso_core` for review. |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2`, `rc4`, `ecb`, `cts`, `cfb8`, `block-modes`, `aes-soft`, `aesni`, `aes-ctr`, `libaes`, `soft-aes`, `aegis`, `ascon-aead`, `xaes-256-gcm`, `deoxys`, `mgm`, `fpe`, `aria`, `belt-block`, `cast6`, `gift-cipher`, `idea`, `kuznyechik`, `magma`, `rc5`, `rc6`, `serpent`, `speck-cipher`, `threefish` or `xtea`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box`, `crypto_secretbox`, `c2-chacha`, `chacha`, `chacha20-poly1305`, `chacha20-poly1305-aead`, `hc-256` or `rabbit`. |
| [`FIPS-PRIMITIVE-RANDOM`](#fips-primitive-random) | Forbids `getrandom`, `rand_chacha`, `rand_hc`, `rand_os`, `rand_jitter`, `rdrand` or `hmac-drbg`. |
| [`FIPS-PRIMITIVE-RSCRYPTO`](#fips-primitive-rscrypto) | Forbids feature `aegis256` of `rscrypto`, feature `aes-gcm` of `rscrypto`, feature `aes-gcm-siv` of `rscrypto`, feature `aes-siv` of `rscrypto`, feature `argon2` of `rscrypto`, feature `ascon-aead` of `rscrypto`, feature `ascon-hash` of `rscrypto`, feature `blake2b` of `rscrypto`, feature `blake2s` of `rscrypto`, feature `blake3` of `rscrypto`, feature `chacha20-rng` of `rscrypto`, feature `chacha20poly1305` of `rscrypto`, feature `ecdsa-p256` of `rscrypto`, feature `ecdsa-p384` of `rscrypto`, feature `ed25519` of `rscrypto`, feature `hkdf` of `rscrypto`, feature `hmac` of `rscrypto`, feature `hmac-sha3` of `rscrypto`, feature `hpke` of `rscrypto`, feature `kmac` of `rscrypto`, feature `ml-dsa` of `rscrypto`, feature `ml-kem` of `rscrypto`, feature `os-entropy` of `rscrypto`, feature `p256-ecdh` of `rscrypto`, feature `p384-ecdh` of `rscrypto`, feature `pbkdf2` of `rscrypto`, feature `poly1305` of `rscrypto`, feature `rsa` of `rscrypto`, feature `scrypt` of `rscrypto`, feature `sha2` of `rscrypto`, feature `sha3` of `rscrypto`, feature `slh-dsa` of `rscrypto`, feature `websocket-sha1` of `rscrypto`, feature `x-wing` of `rscrypto`, feature `x25519` of `rscrypto`, feature `xchacha20poly1305` of `rscrypto`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger`, `streebog`, `sha-1`, `sha1-checked`, `sha1collisiondetection`, `sha1dc`, `sha1-asm`, `sha2-asm`, `sha2-const`, `sha2-const-stable`, `sha3-asm`, `keccak`, `keccak-asm`, `keccak-const`, `tiny-keccak`, `shake`, `cshake`, `k12`, `blake2b_simd`, `blake2s_simd`, `blake2-rfc`, `blake2b-rs`, `ascon-hash`, `belt-hash`, `fsb`, `gost94`, `groestl`, `jh`, `md2`, `shabal`, `skein` or `bitcoin_hashes`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf`, `pbkdf2`, `hmac-sha256`, `hmac-sha512`, `hmac-sha1-compact`, `pmac`, `cbc-mac`, `concat-kdf`, `kbkdf`, `ansi-x963-kdf` or `one-step-kdf`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt`, `balloon-hash`, `rust-argon2`, `argon2rs`, `bcrypt-pbkdf`, `yescrypt`, `sha-crypt` or `pwhash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448`, `cx448`, `p192`, `bp256`, `bp384`, `secp256k1`, `secp256k1-sys`, `libsecp256k1`, `curve25519-dalek-ng`, `ed25519-consensus`, `ed25519-zebra`, `schnorrkel`, `minimal-ed448`, `hpke`, `blst`, `bls12_381`, `opaque-ke`, `voprf`, `spake2` or `srp`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto`, `pqcrypto-*`, `fips203`, `fips204`, `fips205`, `x-wing`, `fn-dsa`, `fn-dsa-*`, `pqc_kyber`, `safe_pqc_kyber`, `pqc_kyber_kyberslash`, `kyberlib`, `pqc_dilithium`, `crystals-dilithium`, `classic-mceliece-rust`, `frodo-kem`, `frodo-kem-rs`, `hbs-lms`, `hqc-kem` or `sntrup-kem`. Excludes `pqcrypto-traits`. |

## Rules

### FIPS-BACKEND-RING

**ring**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ring`.

**Why:** ring implements its own cryptography and has no FIPS 140 validation.

**Fix, with `fips-aws-lc`:** Switch the crate that depends on ring to its aws-lc-rs backend: the notes below cover common clients, and cargo tree -e features -i ring shows which feature brings it in. Then enable rustls's (and aws-lc-rs's) fips feature where the build chooses its cryptography: in the binary, or in a shared crate every binary depends on. Check each resolved rustls version and feature context because host and target builds can differ.

**Fix, with `fips-openssl`:** Switch the crate that depends on ring to OpenSSL: its native-tls or openssl feature, or a rustls provider built on OpenSSL. The notes below cover common clients, and cargo tree -e features -i ring shows which feature brings it in.

**Notes:**

- With `rustls`, `tokio-rustls`, `hyper-rustls` or `rustls-webpki`: Something enables the ring feature of rustls, tokio-rustls, hyper-rustls or rustls-webpki; cargo tree -e features -i ring shows which crate does.
- With `reqwest` (`fips-aws-lc`): reqwest 0.12's rustls-tls features use ring: switch to rustls-tls-native-roots-no-provider (or -webpki-roots-no-provider) and enable rustls's fips feature, or update to reqwest 0.13, whose rustls feature uses aws-lc-rs.
- With `reqwest` (`fips-openssl`): reqwest 0.12's rustls-tls features use ring: use its native-tls feature instead, with default features off.
- With `sqlx` or `sqlx-core` (`fips-aws-lc`): sqlx's tls-rustls feature means tls-rustls-ring: use tls-rustls-aws-lc-rs instead.
- With `sqlx` or `sqlx-core` (`fips-openssl`): sqlx's tls-rustls feature means tls-rustls-ring: use tls-native-tls instead.
- With `ureq` (`fips-aws-lc`): ureq 3's rustls feature uses ring: use rustls-no-provider, enable rustls's fips feature, and pass ureq the FIPS provider.
- With `ureq` (`fips-openssl`): ureq 3's rustls feature uses ring: use its native-tls feature instead.
- With `quinn` or `quinn-proto` (`fips-aws-lc`): quinn's default features use ring: turn them off and enable rustls-aws-lc-rs-fips.
- With `kube` or `kube-client` (`fips-aws-lc`): kube's default features include ring: turn them off and enable client, rustls-tls and aws-lc-rs.
- With `kube` or `kube-client` (`fips-openssl`): kube's default features include ring: turn them off and enable client and openssl-tls.
- With `mongodb` (`fips-aws-lc`): mongodb's rustls-tls feature uses ring before mongodb 3.11: update to 3.11, whose rustls-tls uses aws-lc-rs, or use rustls-tls-aws-lc (with default features off).
- With `mongodb` (`fips-openssl`): mongodb's rustls-tls feature uses ring (aws-lc-rs from mongodb 3.11): use openssl-tls instead (with default features off).
- With `async-nats` (`fips-aws-lc`): async-nats's default features use ring: turn them off and enable fips with the features you use (jetstream, kv, service and so on).
- With `async-nats` (`fips-openssl`): async-nats builds its TLS on rustls with ring or aws-lc-rs only, so it can't use OpenSSL's FIPS provider.
- With `rcgen` (`fips-aws-lc`): rcgen's default features use ring: turn them off and enable fips (with pem if you use it).
- With `rumqttc`: rumqttc 0.25 depends on rustls-webpki 0.102 with its ring feature whatever rumqttc's own features are, so no configuration of it removes ring.
- With `elasticsearch` (`fips-aws-lc`): elasticsearch's rustls-tls feature uses reqwest 0.12's ring backend and has no aws-lc-rs option.
- With `elasticsearch` (`fips-openssl`): elasticsearch's rustls-tls feature uses ring: use its default native-tls feature instead.
- With `openai-api-rs` (`fips-aws-lc`): openai-api-rs's rustls feature uses ring (through reqwest 0.12 and tokio-tungstenite), and its default uses native-tls: neither is AWS-LC. async-openai uses reqwest 0.13's aws-lc-rs.
- With `openai-api-rs` (`fips-openssl`): openai-api-rs's rustls feature uses ring: use its default-tls feature (native-tls) instead.
- With `oauth2` or `openidconnect` (`fips-aws-lc`): oauth2's rustls-tls feature uses reqwest 0.12's ring backend: turn off its default features and give it a reqwest client you built with the FIPS provider.
- With `oauth2` or `openidconnect` (`fips-openssl`): oauth2's rustls-tls feature uses ring: use its native-tls feature instead.
- With `aws-smithy-http-client`, `aws-smithy-runtime` or `aws-config` (`fips-aws-lc`): The AWS SDK's rustls feature builds its legacy client on rustls 0.21 and ring. Turn off the SDK crates' default features, and enable default-https-client, rt-tokio and, with aws-config 1.14 and newer, aws-lc-fips, which puts TLS and request signing on aws-lc-rs's FIPS build. With older releases, add aws-smithy-http-client with rustls-aws-lc-fips, and build the HTTP client with tls::Provider::rustls(CryptoMode::AwsLcFips).
- With `octocrab` (`fips-aws-lc`): octocrab's default features include rustls-ring: turn them off and enable rustls and rustls-aws-lc-rs.
- With `rocket`: rocket's tls feature uses ring; put TLS in front of it (a FIPS-built proxy or load balancer) instead.
- With `poem`: poem's acme features use ring and rcgen's ring backend.
- With `instant-acme` or `rustls-acme` (`fips-aws-lc`): Use the crate's aws-lc-rs (or fips) feature instead of ring, with default features off.
- With `aws-smithy-http-client`, `aws-smithy-runtime` or `aws-config` (`fips-openssl`): The AWS SDK's own HTTP clients do TLS with rustls (on ring or aws-lc-rs) or s2n-tls, not OpenSSL: turn off the SDK crates' default features, and give the SDK an HTTP client built on OpenSSL.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

Checked 2026-11-30 against `ring@0.17.14`, `rustls@0.23.46`, `reqwest@0.12.28`, `reqwest@0.13.5`, `sqlx@0.9.1`, `ureq@3.5.2`, `quinn@0.11.12`, `kube@5.2.0`, `mongodb@3.11.0`, `mongodb@3.10.2`, `async-nats@0.53.0`, `rcgen@0.14.10`, `rumqttc@0.25.1`, `elasticsearch@9.1.0-alpha.1`, `openai-api-rs@10.0.2`, `oauth2@5.0.0`, `aws-smithy-http-client@1.6.2`, `octocrab@0.54.9`, `rocket@0.6.0-rc.1`, `poem@3.1.12`, `instant-acme@0.8.5`, `rustls-acme@0.15.4` and `aws-config@1.15.0`.

### FIPS-BACKEND-BORINGSSL

**BoringSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `boring`, `boring-sys`, `tokio-boring`, `hyper-boring`, `boring2`, `boring-sys2`, `tokio-boring2`, `btls`, `btls-sys`, `tokio-btls`, `rama-boring`, `rama-boring-sys`, `rama-boring-tokio`, `rboring-sys`, `boring-sys-imp`, `boringssl-src`, `bssl-sys`, `bssl-cmake-sys`, `bssl-crypto` or `mundane`.

**Why:** BoringSSL is a second cryptographic library beside the module this preset selects, and the boring crate's fips feature builds BoringSSL's FIPS update stream, not a validated module.

**Fix:** Use the TLS and cryptography of the selected module instead of the crate that pulls BoringSSL in.

**Notes:**

- With `jwt-simple`: jwt-simple uses BoringSSL and pure-Rust crates for its algorithms (see FIPS-AUTH-JWT-SIMPLE).
- With `lettre`: lettre's boring-tls features use BoringSSL: use tokio1-rustls with fips (fips-aws-lc) or tokio1-native-tls (fips-openssl).
- With `wreq`: wreq does its TLS with BoringSSL (btls) whatever its features are: use reqwest instead.
- With `grpcio` or `grpcio-sys` (`fips-aws-lc`): grpcio builds gRPC's C core on BoringSSL by default, or on OpenSSL with its openssl feature, and has no AWS-LC option. tonic does its TLS with rustls.
- With `grpcio` or `grpcio-sys` (`fips-openssl`): grpcio builds gRPC's C core on BoringSSL by default: turn off its default features and enable openssl, with the codec you use. That links the system's OpenSSL without openssl-sys, so FIPS-EVIDENCE-OPENSSL-PROVIDER doesn't ask for its evidence.
- With `openssl` or `openssl-sys`: The unstable_boringssl feature of openssl and openssl-sys builds on BoringSSL: turn it off.
- With `mundane`: Mundane includes BoringSSL in its own build, without a separate boring-sys dependency.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/boring/latest/boring/>, <https://boringssl.googlesource.com/boringssl/+/HEAD/crypto/fipsmodule/FIPS.md>, <https://docs.rs/crate/mundane/0.5.0/source/Cargo.toml>, <https://docs.rs/crate/mundane/0.5.0/source/README.md>

Checked 2026-12-23 against `boring@5.7.2`, `boring-sys@5.7.2`, `hyper-boring@5.7.2`, `jwt-simple@0.15.6`, `lettre@0.11.26`, `tokio-boring@5.7.2`, `boring2@4.15.15`, `boring-sys2@4.15.15`, `tokio-boring2@4.15.15`, `btls@0.5.6`, `btls-sys@0.5.6`, `tokio-btls@0.5.6`, `rama-boring@0.9.0`, `rama-boring-sys@0.9.0`, `rama-boring-tokio@0.9.0`, `rboring-sys@4.11.1`, `boring-sys-imp@4.9.3`, `boringssl-src@0.6.0+e46383f`, `bssl-sys@0.1.0`, `bssl-cmake-sys@0.1.2612080`, `bssl-crypto@0.0.0`, `wreq@0.16.5`, `grpcio@0.13.0`, `grpcio-sys@0.13.0+1.56.2-patched`, `openssl-sys@0.9.119` and `mundane@0.5.0`.

### FIPS-BACKEND-OPENSSL

**OpenSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `openssl`, `openssl-sys`, `ossl`, `ossl-sys`, `native-ossl`, `native-ossl-sys`, `variant-ssl` or `variant-ssl-sys`. Accepted where `openssl-sys` has feature `aws-lc-fips`, with `openssl-sys` itself directly beneath `openssl`, `native-tls`, `tokio-openssl` or `hyper-openssl`.

**Why:** OpenSSL is a second cryptographic library beside AWS-LC: with this preset, cryptography comes from AWS-LC's FIPS module only. The openssl crate is accepted when openssl-sys has its aws-lc-fips feature, which builds it on that module. openssl-sys is still flagged beneath a crate that isn't one of the Rust wrappers checked to use it that way, such as a -sys crate for a C library, which can link the system's OpenSSL whatever openssl-sys does.

**Fix:** Switch the crate that depends on OpenSSL to its rustls (aws-lc-rs) feature, or put the openssl crate on AWS-LC's FIPS module: enable openssl's aws-lc-fips feature (openssl 0.10.74 and newer) in the binary, or in a shared crate every binary depends on. If OpenSSL's FIPS provider is the module you rely on, use the fips-openssl preset instead.

**Notes:**

- With `postgres-openssl`: Use tokio-postgres-rustls with its aws-lc-rs feature instead of postgres-openssl.
- With `rdkafka` or `rdkafka-sys`: librdkafka's ssl feature links OpenSSL, and has no AWS-LC option.
- With `ssh2` or `libssh2-sys`: libssh2-sys builds libssh2 on OpenSSL here: libssh2 does its SSH cryptography with it.
- With `pq-sys`, `pq-src` or `diesel`: libpq (diesel's postgres backend) does its TLS and SCRAM with OpenSSL.
- With `mysqlclient-sys` or `mysqlclient-src`: libmysqlclient (diesel's mysql backend) does its TLS with OpenSSL.
- With `curl`, `curl-sys` or `isahc`: curl-sys's default ssl feature builds libcurl on OpenSSL; its rustls feature builds it on rustls-ffi instead, or use a rustls-based HTTP client.
- With `rustls-openssl`: rustls-openssl is the rustls provider for fips-openssl, not this preset.
- With `actix-web`, `actix-tls` or `actix-http`: actix-web's openssl feature: use rustls-0_23 instead, with rustls's fips feature.
- With `axum-server`, `poem` or `warp`: Use the framework's rustls feature instead of openssl, with rustls's fips feature.
- With `variant-ssl` or `variant-ssl-sys`: variant-ssl is a fork of the openssl crate that builds on OpenSSL, BoringSSL, AWS-LC or Tongsuo: use the openssl crate with aws-lc-fips instead.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/crate/openssl/latest/features>

Checked 2026-12-23 against `openssl@0.10.83`, `openssl-sys@0.9.119`, `postgres-openssl@0.5.3`, `rdkafka@0.40.0`, `libssh2-sys@0.3.4`, `diesel@2.4.1`, `curl-sys@0.4.91+curl-8.22.0`, `rustls-openssl@0.4.2`, `actix-web@4.24.2`, `axum-server@0.9.2`, `tokio-openssl@0.6.5`, `hyper-openssl@0.10.3`, `native-tls@0.2.18`, `ossl@1.5.5`, `ossl-sys@1.5.5`, `native-ossl@0.4.1`, `native-ossl-sys@0.4.1`, `variant-ssl@0.18.11` and `variant-ssl-sys@0.18.11`.

### FIPS-BACKEND-NATIVE-TLS

**native-tls**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `native-tls`. Accepted where `openssl-sys` has feature `aws-lc-fips`.

**Why:** native-tls uses the platform's TLS library, which is OpenSSL on Linux, not AWS-LC, unless openssl-sys has its aws-lc-fips feature, which builds the OpenSSL API native-tls uses there on AWS-LC's FIPS module. The OpenSSL it brings in is covered by this rule.

**Fix:** Switch the crate that depends on native-tls to its rustls feature, and enable rustls's (and aws-lc-rs's) fips feature where the build chooses its cryptography: in the binary, or in a shared crate every binary depends on. Check each resolved rustls version and feature context because host and target builds can differ. Or, on Linux, keep native-tls and add openssl with its aws-lc-fips feature (0.10.74 and newer) there.

**Notes:**

- With `reqwest` or `hyper-tls`: reqwest: use its rustls feature (0.13, aws-lc-rs) or rustls-tls-*-no-provider (0.12), not native-tls.
- With `opensearch`: opensearch's default feature is native-tls: turn off default features and enable rustls-tls.
- With `lettre`: lettre's default features use native-tls: turn them off and enable tokio1-rustls and fips (with smtp-transport, builder and the others you use).
- With `ldap3`: ldap3's default tls feature is native-tls: turn off default features and enable tls-rustls-aws-lc-rs.
- With `tiberius`: tiberius's default features use native-tls: turn them off and enable rustls (with tds80 and the others you use).
- With `sentry`: sentry's transport feature uses native-tls: turn off default features and enable rustls with the others you use.
- With `postgres-native-tls`: Use tokio-postgres-rustls with its aws-lc-rs feature instead of postgres-native-tls.
- With `redis`: redis: use tokio-rustls-comp (or tls-rustls) instead of the native-tls features.
- With `lapin`, `amq-protocol`, `amq-protocol-tcp` or `tcp-stream`: lapin: use its rustls feature instead of native-tls.
- With `sqlx` or `sqlx-core`: sqlx: use tls-rustls-aws-lc-rs instead of tls-native-tls.
- With `openai-api-rs`: openai-api-rs's default is native-tls and its rustls feature is ring: neither is AWS-LC. async-openai uses reqwest 0.13's aws-lc-rs.
- With `oauth2` or `openidconnect`: oauth2: turn off its default features and give it a reqwest client you built with the FIPS provider.

Covers `FIPS-BACKEND-OPENSSL` or `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/native-tls/latest/native_tls/>

Checked 2026-12-23 against `native-tls@0.2.18`, `reqwest@0.13.5`, `opensearch@2.4.0`, `lettre@0.11.26`, `ldap3@0.12.1`, `tiberius@0.13.0`, `sentry@0.49.6`, `postgres-native-tls@0.5.3`, `redis@1.8.5`, `lapin@4.13.0`, `sqlx@0.9.1`, `openai-api-rs@10.0.2`, `oauth2@5.0.0`, `openssl@0.10.83` and `openssl-sys@0.9.119`.

### FIPS-BACKEND-AWS-LC-SYS

**aws-lc-sys used directly**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc).

Flags `aws-lc-sys` for review. Accepted directly beneath `aws-lc-rs` or `openssl-sys`.

**Why:** aws-lc-sys is AWS-LC's non-FIPS build. Beneath aws-lc-rs and openssl-sys it is that crate's fips or aws-lc-fips feature that decides which build is used, and other rules check those. A crate that depends on aws-lc-sys itself either calls the non-FIPS build whatever those features are, or only turns on one of its build features, such as bindgen or prebuilt-nasm: the graph can't tell which.

**Fix:** Look at how the crate the path names uses aws-lc-sys. If it calls it, enable that crate's fips feature, or replace the crate. If it only sets a build feature, waive this rule for it with via.

**Notes:**

- With `mls-rs-crypto-awslc`, `aws-esdk` or `aws-db-esdk`: This crate's default non-fips feature calls aws-lc-sys: turn off its default features and enable fips.

References: <https://docs.rs/aws-lc-sys/latest/aws_lc_sys/>

Checked 2026-12-23 against `aws-lc-sys@0.48.0`, `aws-lc-rs@1.20.0`, `openssl-sys@0.9.119`, `mls-rs-crypto-awslc@0.28.2`, `aws-esdk@1.3.0`, `aws-db-esdk@1.3.1` and `fedimint-core@0.13.0`.

### FIPS-BACKEND-AWS-LC

**AWS-LC**: standard tier, in [`fips-openssl`](#fips-openssl).

Forbids `aws-lc-rs`, `aws-lc-sys` or `aws-lc-fips-sys`.

**Why:** AWS-LC is a second cryptographic library beside OpenSSL: with this preset, cryptography comes from OpenSSL's FIPS provider only.

**Fix:** Turn off the aws-lc-rs backend of the crate that pulls it in, usually by turning off its default features and enabling its native-tls or openssl feature. If AWS-LC's FIPS module is the module you rely on, use the fips-aws-lc preset instead.

**Notes:**

- With `reqwest`: reqwest 0.13's default rustls feature uses aws-lc-rs: turn off default features and enable native-tls.
- With `rustls`, `tokio-rustls` or `hyper-rustls`: rustls's default features select aws-lc-rs: whatever depends on rustls needs default-features = false, and a provider built on OpenSSL (see FIPS-BUILD-RUSTLS-OPENSSL-PROVIDER).
- With `s2n-tls` or `s2n-tls-sys`: s2n-tls builds on AWS-LC.
- With `tonic`: tonic's TLS is rustls with ring or aws-lc-rs: enable tls-native-roots without tls-aws-lc, and install a provider built on OpenSSL.
- With `jsonwebtoken`: jsonwebtoken's aws_lc_rs feature: jsonwebtoken has no OpenSSL backend.
- With `mongodb`: mongodb's rustls-tls feature, on by default, uses aws-lc-rs from mongodb 3.11: turn off default features and enable openssl-tls.
- With `openssl` or `openssl-sys`: The aws-lc and aws-lc-fips features of openssl and openssl-sys build on AWS-LC: turn them off to link the system's OpenSSL.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `aws-lc-rs@1.19.0`, `aws-lc-sys@0.47.0`, `aws-lc-fips-sys@0.14.4`, `reqwest@0.13.5`, `s2n-tls@0.3.48`, `tonic@0.14.9`, `jsonwebtoken@12.0.0`, `mongodb@3.11.0` and `openssl-sys@0.9.119`.

### FIPS-BACKEND-RUSTLS-PROVIDERS

**Other rustls crypto providers**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-mbedpki-provider`, `boring-rustls-provider`, `botan-crypto-provider`, `rustls-pure`, `rustls-scytale`, `rustls-wolfcrypt-provider`, `rustls-ccm`, `rind-rustls`, `rustls-provider-libcrux-pq`, `rustls-provider-rustcrypto-pq`, `rustls-provider-graviola-pq`, `rustls-graviola-quic`, `rustls-rustcrypto-azul`, `rustls-pq-rustcrypto`, `ps-rustcrypto`, `oxitls-rustcrypto-provider`, `oxitls-adapter-rustls-rustcrypto`, `ic-rustls`, `ferritls-rustls`, `rscrypto-rustls`, `glomar-rustls`, `cryptography-rustls`, `moirai-crypto` or `cf-gears-rustls-corecrypto-provider`.

**Why:** A rustls crypto provider, or an extension of one, other than the selected module's: rustls does its cryptography with whichever provider the program installs, and an extension such as rustls-ccm (AES-CCM cipher suites from RustCrypto) or rustls-mbedpki-provider (certificate verification with Mbed TLS) adds cryptography outside the module to it. The rule matches by package name, so a provider taken from git, such as rustls-wolfcrypt-provider, counts too.

**Fix, with `fips-aws-lc`:** Use rustls's own aws-lc-rs provider with its fips feature, and check ClientConfig::fips() and ServerConfig::fips() at startup.

**Fix, with `fips-openssl`:** Use rustls-openssl as the provider, and check ClientConfig::fips() and ServerConfig::fips() at startup.

**Notes:**

- With `web-transport-quinn`: web-transport-quinn uses rind for QUIC's Retry, token and endpoint keys whatever provider the program installs, and for TLS when none is installed.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>, <https://github.com/rustls/rustls/blob/e3da06188ffb6fdb7eb19304da9e28b20f844c3f/PROVIDERS.md>

Checked 2026-11-30 against `rustls-rustcrypto@0.1.0-pre.0`, `rustls-graviola@0.4.0`, `rustls-symcrypt@0.2.3`, `rustls-cng-crypto@0.1.2`, `rustls-mbedcrypto-provider@0.1.2`, `rustls-mbedpki-provider@0.2.1`, `boring-rustls-provider@5.0.1`, `botan-crypto-provider@1.1.0`, `rustls-pure@0.15.5`, `rustls-scytale@0.11.0-dev.3`, `rustls-wolfcrypt-provider@0.1.0`, `rustls-ccm@0.2.1`, `rind-rustls@0.23.5`, `rustls-provider-libcrux-pq@0.1.1`, `rustls-provider-rustcrypto-pq@0.1.1`, `rustls-provider-graviola-pq@0.1.1`, `rustls-graviola-quic@0.4.9`, `rustls-rustcrypto-azul@0.1.5`, `rustls-pq-rustcrypto@0.1.14`, `ps-rustcrypto@0.6.3`, `oxitls-rustcrypto-provider@0.3.0`, `oxitls-adapter-rustls-rustcrypto@0.3.0`, `ic-rustls@0.12.0`, `ferritls-rustls@0.10.0`, `rscrypto-rustls@0.3.0`, `glomar-rustls@0.6.0`, `cryptography-rustls@0.9.2`, `moirai-crypto@0.12.1`, `cf-gears-rustls-corecrypto-provider@0.2.0` and `web-transport-quinn@0.14.0`.

### FIPS-BACKEND-LIBSODIUM

**libsodium**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable`, `dryoc`, `libsodium-rs`, `ssh-libsodium`, `alkali`, `rust_sodium`, `rust_sodium-sys`, `exonum_libsodium-sys`, `halite-sys`, `libsodium-ffi` or `sodium-sys`.

**Why:** libsodium (and dryoc, its pure-Rust port) has no FIPS 140 validation, and most of its algorithms (XSalsa20, ChaCha20-Poly1305, X25519 sealed boxes, Argon2) aren't FIPS-approved.

**Fix:** Use FIPS-approved algorithms, such as AES-GCM and ECDH on P-256, from the selected module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

Checked 2026-12-23 against `sodiumoxide@0.2.7`, `libsodium-sys@0.2.7`, `libsodium-sys-stable@1.25.0`, `dryoc@2.1.1`, `libsodium-rs@0.3.3`, `ssh-libsodium@0.4.0`, `alkali@0.3.0`, `rust_sodium@0.10.2`, `rust_sodium-sys@0.10.4`, `exonum_libsodium-sys@0.0.24`, `halite-sys@0.1.26`, `libsodium-ffi@0.2.2` and `sodium-sys@0.0.4`.

### FIPS-BACKEND-OTHER

**Other cryptographic libraries**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `wolfssl-wolfcrypt`, `wolfcrypt`, `wolfcrypt-rs`, `wolfcrypt-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys`, `cryptoxide`, `libcrux`, `libcrux-*`, `scytale`, `rust-crypto`, `mbedtls-rs`, `mbedtls-rs-sys`, `mbedtls-platform-support`, `psa-crypto`, `psa-crypto-sys`, `botan-src`, `wolf-crypto-sys`, `graviola`, `rind`, `superboring`, `symcrypt`, `symcrypt-sys`, `evercrypt`, `evercrypt-sys`, `hacl-star`, `hacl-star-sys`, `gcrypt`, `libgcrypt-sys`, `gnutls`, `gnutls-sys`, `nss-gk-api`, `bearssl-sys`, `tongsuo-src`, `tink-core`, `tink-aead`, `tink-mac`, `tink-prf`, `tink-daead`, `tink-signature`, `tink-streaming-aead`, `tink-hybrid`, `crypto2` or `cryptography-rs`.

**Why:** A cryptographic library other than the selected module: crypto2, cryptography-rs, orion, Mbed TLS and its PSA Crypto API, Botan, wolfSSL and its wolfCrypt bindings, Nettle, GnuTLS, Libgcrypt, NSS, SymCrypt, liboqs, cryptoxide, libcrux, HACL* and EverCrypt, graviola, rind, superboring, BearSSL, Tongsuo, scytale, the Rust port of Tink (on pure-Rust crates), or the unmaintained rust-crypto. None is the module this preset selects. Some have FIPS 140 certificates of their own for particular builds, such as SymCrypt (#5313), but NIST lists no active certificate for orion, Mbed TLS, liboqs, cryptoxide, libcrux, HACL*, EverCrypt, graviola, rind, superboring, BearSSL, Tongsuo, scytale, the Rust port of Tink or rust-crypto.

**Fix:** Use the equivalent operations of the selected module.

**Notes:**

- With `sequoia-openpgp`: Sequoia's default crypto-nettle backend uses Nettle (see FIPS-PROTOCOL-OPENPGP-SEQUOIA).
- With `jwt-simple`: jwt-simple's pure-rust feature uses superboring, which gives RustCrypto and other pure-Rust crates the boring crate's API (see FIPS-AUTH-JWT-SIMPLE).
- With `web-transport-quinn`: web-transport-quinn uses rind for QUIC's Retry, token and endpoint keys whatever its features and the installed provider are.
- With `variant-ssl` or `variant-ssl-sys`: variant-ssl's tongsuo feature builds Tongsuo, a fork of OpenSSL.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://mbed-tls.readthedocs.io/en/latest/kb/generic/is-mbedtls-fips-certified/>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5313>, <https://docs.rs/crate/crypto2/0.1.2/source/Cargo.toml>, <https://docs.rs/crate/cryptography-rs/0.9.1/source/Cargo.toml>

Checked 2026-12-24 against `orion@0.18.2`, `mbedtls@0.13.6`, `mbedtls-sys-auto@2.28.15`, `botan@0.14.1`, `botan-sys@1.20261104.0`, `wolfssl@8.2.0`, `wolfssl-sys@5.3.0`, `nettle@7.5.0`, `nettle-sys@3.0.0`, `oqs@0.11.0`, `oqs-sys@0.11.0+liboqs-0.13.0`, `cryptoxide@0.6.9`, `libcrux@0.0.9`, `libcrux-ml-kem@0.0.13`, `rust-crypto@0.2.36`, `wolfssl-wolfcrypt@3.0.0`, `wolfcrypt@0.3.0`, `wolfcrypt-rs@0.3.0`, `wolfcrypt-sys@0.3.0`, `scytale@0.11.0`, `mbedtls-rs@0.4.0`, `mbedtls-rs-sys@0.4.0`, `mbedtls-platform-support@0.1.3`, `psa-crypto@0.13.0`, `psa-crypto-sys@0.13.0`, `botan-src@0.31401.0`, `wolf-crypto-sys@0.1.0-alpha.5`, `graviola@0.4.6`, `rind@0.5.0`, `superboring@0.1.19`, `symcrypt@0.6.0`, `symcrypt-sys@0.5.0`, `evercrypt@0.0.11`, `evercrypt-sys@0.0.9`, `hacl-star@0.1.0`, `hacl-star-sys@0.1.0`, `gcrypt@0.7.0`, `libgcrypt-sys@0.7.0`, `gnutls@0.1.3`, `gnutls-sys@0.1.2`, `nss-gk-api@0.3.0`, `bearssl-sys@0.0.4`, `tongsuo-src@850.1.1+8.5.0`, `jwt-simple@0.15.6`, `web-transport-quinn@0.14.0`, `tink-core@0.3.0`, `tink-aead@0.3.0`, `tink-mac@0.3.0`, `tink-prf@0.3.0`, `tink-daead@0.3.0`, `tink-signature@0.3.0`, `tink-streaming-aead@0.3.0`, `tink-hybrid@0.3.0`, `crypto2@0.1.2` and `cryptography-rs@0.9.1`.

### FIPS-BACKEND-SQLCIPHER

**SQLCipher**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `sqlcipher` of `libsqlite3-sys`, feature `bundled-sqlcipher` of `libsqlite3-sys` for review.

**Why:** SQLCipher encrypts an SQLite database in C, with the libcrypto it is linked with. bundled-sqlcipher compiles it and links the system's libcrypto (or Security.framework on Apple platforms), and sqlcipher links the system's own SQLCipher, all without openssl-sys, so nothing else in the graph shows that cryptography.

**Fix, with `fips-aws-lc`:** SQLCipher doesn't use the AWS-LC module aws-lc-rs links. Encrypt the fields that need it with aws-lc-rs, or the volume with a validated product, and drop the SQLCipher feature, or waive this rule with your assessor's agreement.

**Fix, with `fips-openssl`:** Show that the shipped binary's SQLCipher links the system's libcrypto and that the program runs it with OpenSSL's FIPS provider (PRAGMA cipher_provider_version names the library; cipher_fips_status always says 0 with OpenSSL, even on its FIPS provider), and record that in a waiver of this rule. bundled-sqlcipher-vendored-openssl compiles its own OpenSSL, which FIPS-BUILD-OPENSSL-VENDORED forbids.

**Notes:**

- With `rusqlite`: rusqlite's sqlcipher and bundled-sqlcipher features turn on libsqlite3-sys's.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/crate/libsqlite3-sys/latest/source/build.rs>, <https://www.zetetic.net/sqlcipher/sqlcipher-api/>

Checked 2026-12-24 against `libsqlite3-sys@0.41.0`, `rusqlite@0.44.0` and `sqlcipher-src@422.0.0+sqlcipher-4.22.0-sqlite-3.55.0-libtomcrypt-1.18.2`.

### FIPS-BUILD-AWS-LC-RS

**aws-lc-rs without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph.

**Why:** aws-lc-rs is built without its fips feature, so it uses aws-lc-sys, AWS-LC's non-FIPS build.

**Fix:** Enable aws-lc-rs's fips feature where the build chooses its cryptography: in the binary, or in a shared crate every binary depends on. Check each resolved aws-lc-rs version and feature context because host and target builds can differ. The FIPS build needs CMake, Go and a C compiler. Check aws_lc_rs::try_fips_mode() at startup.

**Notes:**

- With `reqwest`: reqwest 0.13's rustls feature enables aws-lc-rs without fips; enabling the fips features of aws-lc-rs and rustls elsewhere in the build makes it the FIPS build.
- With `hyper-rustls`, `tokio-rustls`, `lettre`, `rcgen`, `instant-acme` or `async-nats`: This crate has a fips feature of its own, which enables the FIPS builds it uses.
- With `quinn` or `quinn-proto`: quinn: use rustls-aws-lc-rs-fips instead of rustls-aws-lc-rs.
- With `aws-smithy-http-client`: aws-smithy-http-client: use rustls-aws-lc-fips instead of rustls-aws-lc.

References: <https://docs.rs/aws-lc-rs/latest/aws_lc_rs/>, <https://docs.rs/aws-lc-rs/latest/aws_lc_rs/fn.try_fips_mode.html>, <https://aws.github.io/aws-lc-rs/requirements/linux.html>

Checked 2026-11-30 against `aws-lc-rs@1.19.0`, `aws-lc-rs@1.17.4`, `hyper-rustls@0.27.10`, `tokio-rustls@0.26.6`, `lettre@0.11.24`, `rcgen@0.14.10`, `instant-acme@0.8.5`, `async-nats@0.53.0`, `quinn@0.11.12` and `aws-smithy-http-client@1.5.3`.

### FIPS-BUILD-AWS-LC-NON-FIPS

**Explicit non-fips selection in aws-lc-rs**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids feature `non-fips` of `aws-lc-rs`.

**Why:** aws-lc-rs explicitly requests non-fips. Its build script rejects combining that feature with fips.

**Fix:** Remove the non-fips feature in the dependencies that request it. The separate aws-lc-sys feature can coexist with fips.

References: <https://docs.rs/crate/aws-lc-rs/1.19.0/source/Cargo.toml>, <https://docs.rs/crate/aws-lc-rs/1.20.0/source/Cargo.toml>, <https://docs.rs/crate/aws-lc-rs/1.20.0/source/build.rs>

Checked 2026-12-31 against `aws-lc-rs@1.19.0` and `aws-lc-rs@1.20.0`.

### FIPS-BUILD-RUSTLS

**rustls without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `rustls`, wherever that crate is in the graph at versions `<0.24.0-0`.

**Why:** rustls is built without its fips feature, so its default provider isn't restricted to FIPS-approved algorithms, and the version may have no fips feature at all (rustls before 0.22, which only uses ring). rustls 0.24 moves this choice to its provider's crate: see FIPS-BUILD-RUSTLS-AWS-LC-RS.

**Fix:** Turn off rustls's default features and enable rustls's (and aws-lc-rs's) fips feature where the build chooses its cryptography: in the binary, or in a shared crate every binary depends on. Check each resolved rustls version and feature context because host and target builds can differ (rustls = { version = "0.23", default-features = false, features = ["fips", "std", "tls12"] }). Check ClientConfig::fips() and ServerConfig::fips() at startup. A rustls older than 0.23 comes from a crate that needs updating.

**Notes:**

- With `redis`: redis's rustls features choose no provider: with rustls's fips feature on, rustls uses the FIPS one.
- With `aws-smithy-http-client` or `aws-smithy-runtime`: rustls 0.21 here is the AWS SDK's legacy client: turn off the SDK crates' default features (see the note on FIPS-BACKEND-RING).
- With `instant-acme`: instant-acme's fips feature enables aws-lc-rs's fips feature but not rustls's: enable rustls's in the binary too.

References: <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>

Checked 2026-12-23 against `rustls@0.23.49`, `rustls@0.23.43`, `rustls@0.24.0-dev.4`, `redis@1.8.5`, `aws-smithy-http-client@1.6.2` and `instant-acme@0.8.6`.

### FIPS-BUILD-RUSTLS-AWS-LC-PROVIDER

**rustls 0.24 and later need a matching provider**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires a direct dependency from `rustls-aws-lc-rs` to every version and feature context of `rustls` at versions `>=0.24.0-0`.

**Why:** The graph has a rustls version or feature set without a matching dependency from rustls-aws-lc-rs. From 0.24, rustls takes an explicit provider.

**Fix:** Add a compatible rustls-aws-lc-rs with its fips feature and supply that provider to each TLS configuration. Review custom providers or use of rustls types alone separately.

References: <https://docs.rs/crate/rustls/0.24.0-dev.4/source/Cargo.toml>, <https://docs.rs/crate/rustls-aws-lc-rs/0.24.0-dev.4/source/Cargo.toml>

Checked 2026-12-31 against `rustls@0.24.0-dev.4` and `rustls-aws-lc-rs@0.24.0-dev.4`.

### FIPS-BUILD-RUSTLS-AWS-LC-RS

**rustls-aws-lc-rs's fips feature**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `rustls-aws-lc-rs`, wherever that crate is in the graph.

**Why:** rustls-aws-lc-rs, the aws-lc-rs provider that rustls 0.24 takes as a crate of its own, is built without its fips feature, so it offers algorithms that aren't FIPS-approved.

**Fix:** Enable rustls-aws-lc-rs's fips feature where the build chooses its cryptography: in the binary, or in a shared crate every binary depends on. rustls 0.24 itself has no fips feature. Check ClientConfig::fips() and ServerConfig::fips() at startup.

References: <https://docs.rs/crate/rustls-aws-lc-rs/latest/features>

Checked 2026-12-23 against `rustls-aws-lc-rs@0.24.0-dev.4` and `rustls@0.24.0-dev.4`.

### FIPS-EVIDENCE-AWS-LC-MODULE

**Which AWS-LC module the build links**: standard tier, evidence, in [`fips-aws-lc`](#fips-aws-lc).

Asks for evidence whenever `aws-lc-fips-sys` is in the graph; fails the step only with `unresolved_evidence: deny`. A waiver must name the version: `FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@VERSION: reason`.

**Why:** The graph shows that aws-lc-fips-sys builds or links an AWS-LC FIPS module, not which one. Each release bundles the source of one module version (AWS-LC FIPS 4.3.0 in aws-lc-fips-sys 0.14.5 and 0.14.6, 4.2.0 in 0.14.4, 3.6.0 in 0.13.17, 3.1.0 in 0.13.11) and builds it unless it is pointed at a separately built module; without AWS_LC_FIPS_SYS_USE_SYSTEM=1 it looks for one and falls back to the bundled source quietly. A certificate covers one module version built as its security policy says: AWS-LC FIPS 4.0.0 (certificates #5596 for the static module and #5595 for the dynamic one), 3.1.0 (#5314 static, #5298 dynamic) or 2.0.0 (#4816 static, #5429 dynamic). Bundling a certified version's source doesn't by itself make a build of it the validated module.

**Show:** Record the certificate, linkage, build and approved mode for the shipped artifact. Follow the exact security policy, including its platform and source requirements. With aws-lc-fips-sys 0.14.4 and 0.14.6, an explicit AWS_LC_FIPS_SYS_SYSTEM_DIR requires matching bindings and FIPS module generation 4 or newer. Check the actual version with awslc_version_string(), the linkage and approved mode, including aws_lc_rs::try_fips_mode() where available. Reference the evidence in a waiver for the exact aws-lc-fips-sys version and renew it when the build or deployment changes.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5596>, <https://csrc.nist.gov/CSRC/media/projects/cryptographic-module-validation-program/documents/security-policies/140sp5596.pdf>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5595>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5314>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5298>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/4816>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5429>, <https://crates.io/crates/aws-lc-fips-sys>, <https://github.com/aws/aws-lc/blob/main/crypto/fipsmodule/FIPS.md>, <https://docs.rs/crate/aws-lc-fips-sys/0.14.6/source/builder/system_library.rs>

Checked 2026-12-23 against `aws-lc-fips-sys@0.14.6`, `aws-lc-fips-sys@0.14.5`, `aws-lc-fips-sys@0.14.4`, `aws-lc-fips-sys@0.13.17` and `aws-lc-fips-sys@0.13.11`.

### FIPS-BUILD-OPENSSL-VENDORED

**OpenSSL compiled into the build**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `openssl-src`.

**Why:** The graph includes openssl-src, which supports building a private copy of OpenSSL. This preset excludes that dependency even when an environment override might select the system library. Inspect the actual linkage separately.

**Fix, with `fips-aws-lc`:** Remove the dependency on OpenSSL (see FIPS-BACKEND-OPENSSL).

**Fix, with `fips-openssl`:** Turn off the vendored feature of whatever enables it (openssl, openssl-sys, native-tls, or a client's vendored-openssl or native-tls-vendored feature), so the build links the system's OpenSSL, whose FIPS provider is a validated version installed with openssl fipsinstall.

**Notes:**

- With `rdkafka` or `rdkafka-sys`: rdkafka: use its ssl feature, not ssl-vendored.
- With `reqwest`, `native-tls`, `hyper-tls`, `tokio-native-tls`, `async-openai` or `tokio-tungstenite`: Use the native-tls feature, not native-tls-vendored (or vendored).
- With `tiberius`, `lapin`, `fred`, `libssh2-sys`, `ssh2`, `git2`, `libgit2-sys` or `curl-sys`: Turn off this crate's vendored-openssl feature.

References: <https://docs.openssl.org/3.5/man7/fips_module/>, <https://github.com/alexcrichton/openssl-src-rs>

Checked 2026-11-30 against `openssl-src@300.6.1+3.6.3`, `openssl-src@400.0.2+4.0.3`, `rdkafka@0.40.0` and `native-tls@0.2.18`.

### FIPS-EVIDENCE-OPENSSL-PROVIDER

**Whether OpenSSL runs a validated FIPS provider**: standard tier, evidence, in [`fips-openssl`](#fips-openssl).

Asks for evidence whenever `openssl-sys`, `ossl`, `native-ossl-sys`, `variant-ssl-sys` or `ossl-sys` is in the graph; fails the step only with `unresolved_evidence: deny`.

**Why:** The graph contains a binding that can use OpenSSL. The actual library, provider and approved services depend on the build and runtime configuration.

**Show:** Record the actual libcrypto linkage, installed provider version and integrity, certificate, environment and configuration for this artifact. Follow the applicable security policy, for example #4985 for 3.1.2 or #5586 for 3.5.9. Confirm the provider loads and the required operations use approved services in the application library context. EVP_default_properties_is_fips_enabled only checks the fips=yes default property. Reference the evidence in a scoped waiver.

**Notes:**

- With `ossl`: ossl's ossl-sys compiles OpenSSL from the source KRYOPTIC_OPENSSL_SOURCES names unless ossl's dynamic feature is on, which links the system's: only the system's can have a validated provider installed beside it.
- With `variant-ssl` or `variant-ssl-sys`: variant-ssl is a fork of the openssl crate that can also build on BoringSSL, AWS-LC or Tongsuo: evidence for OpenSSL's provider holds only where it links OpenSSL.

References: <https://docs.openssl.org/3.5/man7/fips_module/>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/4985>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5586>, <https://docs.openssl.org/3.5/man3/EVP_set_default_properties/>, <https://docs.rs/crate/ossl-sys/1.5.5/source/Cargo.toml>

Checked 2026-12-23 against `openssl-sys@0.9.119`, `ossl@1.5.5`, `ossl-sys@1.5.5`, `native-ossl-sys@0.4.1` and `variant-ssl-sys@0.18.11`.

### FIPS-BUILD-RUSTLS-OPENSSL-PROVIDER

**rustls without an OpenSSL provider**: standard tier, in [`fips-openssl`](#fips-openssl).

Requires a direct dependency from `rustls-openssl` to every version and feature context of `rustls`.

**Why:** A rustls version or feature set lacks a matching dependency from rustls-openssl. A provider for a different version cannot configure it.

**Fix:** Select compatible rustls and rustls-openssl versions. Add rustls-openssl, call rustls_openssl::fips::enable() (unless openssl.cnf already loads the FIPS provider), install rustls_openssl::default_provider() as the process default before building any rustls configuration, set require_ems, and check ClientConfig::fips() and ServerConfig::fips(). Or use native-tls instead of rustls.

**Notes:**

- With `async-nats`, `quinn`, `quinn-proto` or `mongodb`: This crate builds rustls configurations with its own ring or aws-lc-rs provider, so it can't use rustls-openssl.

References: <https://docs.rs/rustls-openssl/latest/rustls_openssl/fips/index.html>, <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>, <https://docs.rs/crate/rustls/0.23.49/source/Cargo.toml>, <https://docs.rs/crate/rustls/0.24.0-dev.4/source/Cargo.toml>, <https://docs.rs/crate/rustls-openssl/0.4.2/source/Cargo.toml>

Checked 2026-11-30 against `rustls-openssl@0.4.2`, `rustls@0.23.46`, `rustls@0.23.49` and `rustls@0.24.0-dev.4`.

### FIPS-AUTH-POSTGRES-SCRAM

**PostgreSQL password authentication in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `postgres-protocol` or `sqlx-postgres` for review.

**Why:** tokio-postgres (through postgres-protocol) and sqlx compute PostgreSQL's SCRAM-SHA-256 and MD5 password authentication with pure-Rust sha2, hmac and md-5, outside the module, whenever they log in with a password.

**Fix, with `fips-aws-lc`:** Decide whether password authentication can run. Where it can't, because the client authenticates with TLS client certificates (pg_hba.conf's cert method) or peer authentication over a Unix socket, waive this rule with that reason, scoped with via to the crate that wraps the client if you have one. Where it can, it needs an exception your assessor agrees to.

**Fix, with `fips-openssl`:** Decide whether password authentication can run. Where it can't, because the client authenticates with TLS client certificates (pg_hba.conf's cert method) or peer authentication over a Unix socket, waive this rule with that reason, scoped with via to the crate that wraps the client if you have one. A client built on libpq, such as diesel's postgres backend, runs SCRAM in libpq on OpenSSL instead.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.postgresql.org/docs/current/sasl-authentication.html>, <https://www.postgresql.org/docs/current/auth-cert.html>

Checked 2026-11-30 against `postgres-protocol@0.6.12`, `tokio-postgres@0.7.18`, `sqlx-postgres@0.9.1` and `tokio-postgres-rustls@0.14.0`.

### FIPS-AUTH-MYSQL

**MySQL password authentication in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `mysql_common` or `sqlx-mysql` for review.

**Why:** mysql_async (through mysql_common) and sqlx compute MySQL's mysql_native_password (SHA-1) and caching_sha2_password (SHA-256, and RSA with sqlx's mysql-rsa) password exchanges with pure-Rust crates, outside the module.

**Fix:** Decide whether a password exchange can run. Where it can't, such as with auth_socket over a Unix socket, waive this rule with that reason; where it can, it needs an exception your assessor agrees to.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://dev.mysql.com/doc/refman/8.4/en/caching-sha2-pluggable-authentication.html>

Checked 2026-11-30 against `mysql_common@0.37.3`, `mysql_async@0.37.1` and `sqlx-mysql@0.9.1`.

### FIPS-AUTH-MONGODB

**MongoDB password authentication in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `mongodb` for review.

**Why:** The mongodb driver computes SCRAM-SHA-1 and SCRAM-SHA-256 password authentication with pure-Rust sha1, sha2, hmac, pbkdf2 and md-5, outside the module.

**Fix:** Authenticate with X.509 client certificates (MONGODB-X509) over TLS, which needs no password exchange, then waive this rule with that reason. The waiver covers the driver's hashes, not its TLS backend, which other rules check.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.mongodb.com/docs/manual/core/security-scram/>, <https://www.mongodb.com/docs/manual/core/security-x.509/>

Checked 2026-11-30 against `mongodb@3.10.2`.

### FIPS-AUTH-NATS-NKEYS

**NATS NKey authentication**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `nkeys`.

**Why:** nkeys signs NATS authentication challenges (NKeys and credentials files) with pure-Rust Ed25519 (ed25519-dalek), outside the module.

**Fix:** Build async-nats without its nkeys feature (default-features = false, with the features you use), and authenticate with TLS client certificates, or a token or user and password over TLS.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.nats.io/running-a-nats-service/configuration/securing_nats/auth_intro/nkey_auth>

Checked 2026-11-30 against `nkeys@0.4.5` and `async-nats@0.53.0`.

### FIPS-AUTH-AWS-SIGV4

**AWS request signing in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `aws-sigv4` for review. Accepted where `aws-sigv4` has feature `aws-lc-rs-fips`.

**Why:** aws-sigv4 signs every AWS request (SigV4's HMAC-SHA-256, and SigV4a's ECDSA P-256) with pure-Rust hmac, sha2 and p256, outside the module, unless its aws-lc-rs-fips feature (aws-sigv4 1.7 and newer) is on, which signs with aws-lc-rs's FIPS build.

**Fix, with `fips-aws-lc`:** Enable aws-lc-fips on aws-config (1.14 and newer) or on the service crates, or aws-lc-rs-fips on aws-sigv4 itself (1.7 and newer). aws-sigv4 still depends on hmac and sha2 then, without using them for signing, so the strict tier reports them as findings of their own; building with RUSTFLAGS="--cfg aws_sdk_fips_only" takes them out of the graph, and fails the build where the AWS-LC backend is missing.

**Fix, with `fips-openssl`:** aws-sigv4 has no OpenSSL backend: its aws-lc-rs and aws-lc-rs-fips features sign with AWS-LC, which this preset forbids (FIPS-BACKEND-AWS-LC). Turn off the sigv4a feature if you don't use multi-Region access points (default features off on the SDK crates). The signing itself needs an exception your assessor agrees to, recorded as a waiver of this rule, or a signer that uses the module.

**Notes:**

- With `opensearch`: opensearch's aws-auth feature signs requests with aws-sigv4.
- With `mongodb`: mongodb's aws-auth feature signs with aws-sigv4.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv.html>, <https://docs.rs/aws-sigv4/latest/aws_sigv4/>

Checked 2026-12-23 against `aws-sigv4@1.7.1`, `aws-config@1.15.0` and `opensearch@2.4.0`.

### FIPS-AUTH-CLOUD-SIGNING

**Cloud request signing in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `rust-s3`, `rusty-s3`, `minio`, `rusoto_signature`, `aws-sign-v4`, `google-cloud-auth` or `azure_messaging_eventhubs` for review. Accepted where `rusty-s3` has feature `aws-lc-rs`.

**Why:** These clients authenticate cloud requests with pure-Rust hmac and sha2, outside the module: some sign every request, others only with one kind of credential.

**Fix, with `fips-aws-lc`:** For S3, use the AWS SDK with its FIPS signing (see FIPS-AUTH-AWS-SIGV4), or rusty-s3 with its aws-lc-rs feature and default features off. Where the crate signs only with a credential the program never configures, waive this rule for that crate with that reason.

**Fix, with `fips-openssl`:** None of them signs with OpenSSL: sign with a client that does, or with the openssl crate. Where the crate signs only with a credential the program never configures, waive this rule for that crate with that reason.

**Notes:**

- With `google-cloud-auth`: google-cloud-auth signs with pure-Rust hmac and sha2 only for workload identity federation from AWS (an external account with an AWS credential source). It signs service account tokens with the rustls crypto provider.
- With `azure_messaging_eventhubs`: azure_messaging_eventhubs signs with pure-Rust hmac and sha2 only when it is opened with a connection string that holds a shared access key, not with a Microsoft Entra ID credential.
- With `aws-sign-v4`: aws-sign-v4 computes the HMAC with ring and only the hashes with sha2, so ring (FIPS-BACKEND-RING) is a finding of its own.
- With `rusoto_signature`: Rusoto is no longer maintained; the AWS SDK for Rust replaces it.
- With `minio`: minio's ring feature signs with ring, which FIPS-BACKEND-RING forbids.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv.html>

Checked 2026-12-24 against `rust-s3@0.39.0`, `rusty-s3@0.12.0`, `minio@0.4.0`, `rusoto_signature@0.48.0`, `aws-sign-v4@0.3.0`, `google-cloud-auth@1.20.0` and `azure_messaging_eventhubs@0.17.1`.

### FIPS-AUTH-CLOUD-SIGNING-FEATURES

**Cloud credentials signed in pure Rust, by feature**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `hmac_rust` of `azure_core`, feature `external-account` of `gcloud-auth`, feature `credentials-login` of `aws-config` for review.

**Why:** The feature authenticates with pure-Rust crates, outside the module: azure_core's hmac_rust signs shared keys and SAS tokens with hmac and sha2, gcloud-auth's external-account signs AWS-sourced credentials with them, and aws-config's credentials-login signs with p256 for `aws login` sessions.

**Fix, with `fips-aws-lc`:** Turn the feature off: use Microsoft Entra ID credentials with Azure, and roles or IAM Identity Center with AWS. azure_core's hmac_openssl feature needs openssl's aws-lc-fips feature to be on the module.

**Fix, with `fips-openssl`:** Turn the feature off, or use azure_core's hmac_openssl feature instead (azure_storage's default features turn hmac_rust on).

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `azure_core@1.1.0`, `azure_storage@0.21.0`, `gcloud-auth@1.5.0` and `aws-config@1.15.0`.

### FIPS-AUTH-REQSIGN

**reqsign's pure-Rust signing**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `reqsign`, `reqsign-core` or `reqsign-crypto-rustcrypto` at versions `<0.17.0-0` or `>=1.0.0-0, <4.0.0-0`.

**Why:** reqsign signs requests to S3, Google Cloud Storage, Azure and other services with pure-Rust crates such as hmac and sha2, outside the module: in reqsign itself before 0.17, in reqsign-core before 4.0, and since then in reqsign-crypto-rustcrypto, its default provider.

**Fix:** Use reqsign 0.21 or newer without its default-crypto feature, and give it a CryptoProvider that calls the module.

**Notes:**

- With `opendal` or `opendal-core`: opendal 0.60's default features turn on reqsign-default-crypto, which adds reqsign-crypto-rustcrypto. Turn default features off, enable the others you use, and install a provider on the module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/reqsign-core/latest/reqsign_core/crypto/trait.CryptoProvider.html>

Checked 2026-12-24 against `reqsign@0.16.5`, `reqsign@0.20.9`, `reqsign@0.21.0`, `reqsign-core@3.3.4`, `reqsign-core@4.0.0`, `reqsign-crypto-rustcrypto@1.0.0` and `opendal@0.60.0`.

### FIPS-AUTH-NTLM-KERBEROS

**NTLM and Kerberos in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `winauth`, `sspi`, `picky-krb` or `kerberos_crypto`.

**Why:** winauth and sspi implement NTLM (and sspi Kerberos) in pure Rust, and picky-krb and kerberos_crypto Kerberos's encryption and checksums. NTLM is built on MD4, MD5, HMAC-MD5 and RC4, none of them FIPS-approved.

**Fix:** Authenticate another way: SQL Server or LDAP accounts over the module's TLS, or Kerberos through the system's GSSAPI library.

**Notes:**

- With `tiberius`: tiberius's default features include winauth: turn them off and enable tds80 and the others you use.
- With `ldap3`: ldap3's ntlm feature uses sspi.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-nlmp/b38c36ed-2804-4868-a9ff-8dd3182128e4>

Checked 2026-12-24 against `winauth@0.0.5`, `sspi@0.16.1`, `tiberius@0.13.0`, `ldap3@0.12.1`, `picky-krb@0.14.0` and `kerberos_crypto@0.3.7`.

### FIPS-AUTH-JWT-RUST-CRYPTO

**jsonwebtoken's pure-Rust backend**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `rust_crypto` of `jsonwebtoken`.

**Why:** jsonwebtoken's rust_crypto feature signs and verifies tokens with pure-Rust hmac, sha2, rsa, p256, p384 and ed25519-dalek, outside the module.

**Fix, with `fips-aws-lc`:** Use jsonwebtoken's aws_lc_rs feature instead (with aws-lc-rs's fips feature declared yourself).

**Fix, with `fips-openssl`:** jsonwebtoken has no OpenSSL backend: sign and verify tokens with the openssl crate, or a JOSE library built on it, such as josekit.

**Notes:**

- With `octocrab`: octocrab: use jwt-aws-lc-rs, not jwt-rust-crypto.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `jsonwebtoken@12.0.0` and `octocrab@0.54.9`.

### FIPS-AUTH-JWT-SIMPLE

**jwt-simple**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `jwt-simple`.

**Why:** jwt-simple signs and verifies tokens with BoringSSL and pure-Rust crates (k256, p256, ed25519-compact, ml-dsa), outside the module.

**Fix, with `fips-aws-lc`:** Use jsonwebtoken with its aws_lc_rs feature.

**Fix, with `fips-openssl`:** Use the openssl crate, or a JOSE library built on it, such as josekit.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `jwt-simple@0.12.17`.

### FIPS-AUTH-TOKENS

**Signed and encrypted tokens in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `jwt`, `jwt-compact`, `snowflake-jwt`, `biscuit-auth`, `pasetors`, `rusty_paseto`, `itsdangerous` or `oauth1-request`.

**Why:** These crates sign, verify or encrypt tokens with pure-Rust crates, outside the module. PASETO's encrypted v2 and v4 tokens also use algorithms that aren't FIPS-approved (XChaCha20 and BLAKE2b).

**Fix, with `fips-aws-lc`:** Use JWTs with jsonwebtoken's aws_lc_rs feature (with aws-lc-rs's fips feature declared yourself).

**Fix, with `fips-openssl`:** Use JWTs with the openssl crate, or with a JOSE library built on it, such as josekit.

**Notes:**

- With `jwt`: jwt always computes HMAC with pure-Rust crates. Its openssl feature adds RSA and ECDSA on the openssl crate: if the program signs and verifies only with those (PKeyWithDigest), waive this rule for jwt with that reason.
- With `snowflake-jwt`: Snowflake's key-pair tokens are ordinary RS256 JWTs, which a JWT library on the module can sign; the key's SHA-256 fingerprint they name can come from the module too.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://paseto.io/>

Checked 2026-12-24 against `jwt@0.16.0`, `jwt-compact@0.8.0`, `snowflake-jwt@0.3.1`, `biscuit-auth@7.0.0`, `pasetors@0.9.0`, `rusty_paseto@0.10.2`, `itsdangerous@0.4.1` and `oauth1-request@0.6.1`.

### FIPS-AUTH-TOKEN-FEATURES

**Tokens in pure Rust, by feature**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `*-rustcrypto` of `josekit`, feature `ed25519-dalek` of `josekit`, feature `x25519-dalek` of `josekit`, feature `ed448-goldilocks-plus` of `josekit`, feature `x448-goldilocks-plus` of `josekit`, feature `rustcrypto` of `fernet`, feature `key-pair-auth` of `snowflake-connector-rs`, feature `request-state` of `rmcp`.

**Why:** The feature makes the crate sign, verify or encrypt tokens with pure-Rust crates, outside the module.

**Fix, with `fips-aws-lc`:** Turn the feature off, and use jsonwebtoken's aws_lc_rs feature for JWTs. josekit's own aws-lc-rs feature turns on aws-lc-rs's non-fips feature, which doesn't build together with fips.

**Fix, with `fips-openssl`:** Turn the feature off. josekit and fernet use OpenSSL with their default openssl feature.

**Notes:**

- With `snowflake-connector-rs`: snowflake-connector-rs's default features include key-pair-auth, which signs its login token with the rsa crate.
- With `rmcp`: rmcp's request-state feature seals a server's requestState with pure-Rust HMAC-SHA-256.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `josekit@0.11.1`, `fernet@0.2.2`, `snowflake-connector-rs@1.2.0` and `rmcp@3.16.0`.

### FIPS-AUTH-ONE-TIME-PASSWORDS

**One-time passwords in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `totp-rs`, `totp-lite`, `google-authenticator`, `slauth` or `libreauth`.

**Why:** These crates compute one-time passwords (HOTP and TOTP) with pure-Rust hmac, sha1 and sha2, outside the module.

**Fix:** A one-time password is one HMAC and a truncation (RFC 4226 and RFC 6238): compute the HMAC with the module, or have an identity provider check the second factor.

**Notes:**

- With `slauth`: slauth's webauthn features also verify WebAuthn signatures with pure-Rust crates.
- With `libreauth`: libreauth's password module also hashes passwords with pure-Rust crates.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.rfc-editor.org/rfc/rfc4226>, <https://www.rfc-editor.org/rfc/rfc6238>

Checked 2026-12-24 against `totp-rs@6.0.0`, `totp-lite@2.0.1`, `google-authenticator@0.5.0`, `slauth@0.9.0` and `libreauth@0.18.1`.

### FIPS-AUTH-OIDC

**OpenID Connect token verification in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `openidconnect` for review.

**Why:** openidconnect verifies ID token signatures with pure-Rust rsa, p256, p384, ed25519-dalek and hmac, outside the module.

**Fix:** Verify ID tokens with the module, such as with jsonwebtoken's aws_lc_rs feature (fips-aws-lc) or the openssl crate (fips-openssl), and keep openidconnect out of the build, or waive this rule with your assessor's agreement.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `openidconnect@4.1.0`.

### FIPS-AUTH-WEBAUTHN

**WebAuthn verification in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `webauthn-rs-core` at versions `>=0.6` for review.

**Why:** webauthn-rs 0.6 and newer verify passkey registrations and assertions with pure-Rust rsa, p256 and sha2, outside the module. (0.5 verified them with OpenSSL, which the backend rules judge.)

**Fix:** Waive this rule with your assessor's agreement, or verify assertions with the module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `webauthn-rs-core@0.6.2` and `webauthn-rs-core@0.5.4`.

### FIPS-AUTH-ARTIFACT-SIGNATURES

**Artifact and update signatures in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `minisign-verify`, `minisign`, `zipsign-api` or `sigstore`.

**Why:** These crates verify (and some make) the signatures of downloaded files and updates outside the module. minisign-verify has Ed25519, BLAKE2b and SLH-DSA of its own and no dependencies, so nothing else in the graph shows them.

**Fix, with `fips-aws-lc`:** Verify the signature with aws-lc-rs. For Sigstore bundles, sigstore-verify verifies and hashes with aws-lc-rs (curve25519-dalek only checks that an Ed25519 key is well formed).

**Fix, with `fips-openssl`:** Verify the signature with the openssl crate.

**Notes:**

- With `tauri-plugin-updater` or `cargo-packager-updater`: Tauri's updaters verify every update with minisign-verify.
- With `self_update`: self_update's signatures feature verifies releases with zipsign-api.
- With `sigstore`: sigstore verifies signatures with OpenSSL or aws-lc-rs, but hashes what they sign with sha2, signs bundles with p256 and protects private keys with scrypt and crypto_secretbox.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://jedisct1.github.io/minisign/>

Checked 2026-12-24 against `minisign-verify@0.3.2`, `minisign@0.11.0`, `zipsign-api@0.3.0`, `sigstore@0.16.0`, `sigstore-verify@0.18.0`, `tauri-plugin-updater@2.14.1`, `cargo-packager-updater@0.2.3` and `self_update@1.4.0`.

### FIPS-AUTH-DKIM

**DKIM signatures in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `dkim` of `lettre`, feature `rust-crypto` of `mail-auth`.

**Why:** The feature signs mail (and in mail-auth verifies it) with the pure-Rust rsa, ed25519-dalek and sha2, outside the module.

**Fix, with `fips-aws-lc`:** Let the mail server sign, or use mail-auth's aws-lc-rs feature with rust-crypto off.

**Fix, with `fips-openssl`:** Let the mail server sign with the system's OpenSSL, or sign with the openssl crate.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `lettre@0.11.26` and `mail-auth@0.17.3`.

### FIPS-AUTH-SASL

**SASL password authentication in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `scram-sha-1` of `rsasl`, feature `scram-sha-2` of `rsasl`, feature `scram` of `fe2o3-amqp`, feature `cram-md5` of `mail-send`, feature `digest-md5` of `mail-send` for review.

**Why:** The feature authenticates with a password by SCRAM (PBKDF2 and HMAC) or CRAM-MD5 and DIGEST-MD5 (MD5, which isn't FIPS-approved), computed by pure-Rust crates outside the module.

**Fix:** Authenticate with a client certificate, or a token over the module's TLS, and turn the feature off where you can. Where the program never configures such a password, waive this rule with that reason.

**Notes:**

- With `rskafka`: rskafka always turns on rsasl's scram-sha-2: only SASL SCRAM credentials use it, not PLAIN, OAUTHBEARER or TLS client certificates.
- With `mail-send`: mail-send's default features include cram-md5 and digest-md5.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.rfc-editor.org/rfc/rfc5802>

Checked 2026-12-24 against `rsasl@2.3.1`, `rskafka@0.6.0`, `fe2o3-amqp@0.18.4` and `mail-send@0.7.0`.

### FIPS-PROTOCOL-SSH

**SSH in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `russh`, `thrussh`, `russh-keys`, `thrussh-keys` or `makiko`.

**Why:** russh implements SSH's key exchange, ciphers and signatures largely with pure-Rust crates (curve25519-dalek, ed25519-dalek, rsa, p256, aes, ctr, chacha20, poly1305, ml-kem), outside the module, even with its aws-lc-rs feature. russh-keys and makiko use such crates too. thrussh and thrussh-keys use libsodium and pure-Rust crates, with OpenSSL only as an option.

**Fix, with `fips-aws-lc`:** Run the system's FIPS-mode OpenSSH, or waive this rule with your assessor's agreement.

**Fix, with `fips-openssl`:** Use ssh2, which runs libssh2 on the system's OpenSSL, or the system's FIPS-mode OpenSSH.

Covers `FIPS-PRIMITIVE-*` or `FIPS-PROTOCOL-SSH-KEYS` findings that only its own findings bring in.

Checked 2026-12-24 against `thrussh@0.49.0`, `russh@0.66.2`, `russh-keys@0.49.2`, `thrussh-keys@0.45.0` and `makiko@0.2.5`.

### FIPS-PROTOCOL-SSH-KEYS

**ssh-key's cryptography**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `rsa` of `ssh-key`, feature `dsa` of `ssh-key`, feature `ed25519` of `ssh-key`, feature `p256` of `ssh-key`, feature `p384` of `ssh-key`, feature `p521` of `ssh-key`, feature `mldsa` of `ssh-key`, feature `encryption` of `ssh-key`, feature `ppk` of `ssh-key` for review.

**Why:** With this feature, ssh-key generates keys and signs or verifies with them, or decrypts protected private keys, using pure-Rust crates outside the module. Without such features it only reads and writes key files.

**Fix:** Turn the feature off if the program only parses keys. For signatures and certificates use the system's FIPS-mode OpenSSH (ssh-keygen), or waive this rule with that decision.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `ssh-key@0.7.1`.

### FIPS-PROTOCOL-OPENPGP

**rPGP**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `pgp`.

**Why:** rPGP (the pgp crate) computes OpenPGP encryption and signatures with pure-Rust crates, outside the module.

**Fix:** Use an OpenPGP implementation built on the module, such as Sequoia's crypto-openssl backend under fips-openssl, or a format the module supports, such as CMS.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `pgp@0.16.0`.

### FIPS-PROTOCOL-OPENPGP-SEQUOIA

**Sequoia's backends outside the module**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `crypto-nettle` of `sequoia-openpgp`, feature `crypto-rust` of `sequoia-openpgp`, feature `crypto-botan` of `sequoia-openpgp`, feature `crypto-botan2` of `sequoia-openpgp`, feature `crypto-cng` of `sequoia-openpgp`.

**Why:** Sequoia does its cryptography with the backend a feature selects: crypto-nettle (the default), crypto-rust, crypto-botan and crypto-cng are outside the module this preset selects.

**Fix, with `fips-aws-lc`:** Sequoia has no AWS-LC backend: use a format the module supports, such as CMS, or waive this rule with your assessor's agreement.

**Fix, with `fips-openssl`:** Build Sequoia with default features off and its crypto-openssl backend.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `sequoia-openpgp@2.5.0`.

### FIPS-PROTOCOL-AGE

**age**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `age` or `age-core`.

**Why:** age encrypts files with X25519, ChaCha20-Poly1305, HKDF and scrypt in pure Rust: algorithms FIPS 140 doesn't approve, outside the module.

**Fix:** Encrypt with AES-GCM and ECDH on P-256 or P-384 from the module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `age@0.11.5` and `age-core@0.11.0`.

### FIPS-PROTOCOL-NOISE

**snow's built-in cryptography**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `default-resolver` of `snow`, feature `ring` of `snow`.

**Why:** snow's built-in resolvers do the Noise protocol's cryptography outside the module: default-resolver with pure-Rust crates (curve25519-dalek, chacha20poly1305, aes-gcm, blake2, sha2), and ring with ring.

**Fix:** Turn off snow's default features and give it a CryptoResolver backed by the module, or use TLS from the module instead. Noise's standard key agreement is X25519 or X448, so check with your assessor that the resolver's algorithms are approved.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `snow@0.10.0`.

### FIPS-PROTOCOL-WIREGUARD

**WireGuard in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `boringtun`, `boringtun-easytier`, `defguard_boringtun` or `gotatun`.

**Why:** WireGuard uses only X25519, ChaCha20-Poly1305 and BLAKE2s, and has no option for FIPS-approved ciphers or hashes, whichever library computes them.

**Fix:** Use TLS from the module, or IPsec from a validated module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.wireguard.com/protocol/>

Checked 2026-12-24 against `boringtun@0.7.1`, `boringtun-easytier@0.6.1`, `defguard_boringtun@0.7.3` and `gotatun@0.11.0`.

### FIPS-PROTOCOL-WEBRTC

**DTLS and SRTP in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `webrtc-dtls`, `dtls`, `webrtc-srtp`, `rtc-crypto` or `str0m-rust-crypto`.

**Why:** These crates implement WebRTC's DTLS and SRTP with pure-Rust crates (aes, ctr, ccm, hmac, sha1, p256, x25519-dalek), outside the module. webrtc-srtp's openssl feature and rtc-crypto's aws-lc-rs feature move only some of it to those libraries.

**Fix, with `fips-aws-lc`:** Use str0m with its aws-lc-rs feature (and aws-lc-rs's fips feature declared yourself), and offer only approved cipher suites other than AES-CCM, which dimpl, its DTLS library, computes with the pure-Rust aes and ccm.

**Fix, with `fips-openssl`:** Use str0m with its openssl feature, or a media server built on the system's OpenSSL.

**Notes:**

- With `webrtc`: webrtc uses webrtc-srtp and dtls (webrtc-dtls before) up to 0.17, and rtc-crypto since.
- With `rtc-crypto`: rtc-crypto's default crypto-ring feature also uses ring (FIPS-BACKEND-RING).

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `webrtc@0.17.4`, `webrtc@0.21.4`, `webrtc-dtls@0.12.0`, `dtls@0.17.4`, `webrtc-srtp@0.17.4`, `rtc-crypto@0.21.4`, `str0m@0.26.0`, `str0m-rust-crypto@0.7.0` and `str0m-aws-lc-rs@0.7.0`.

### FIPS-PROTOCOL-E2E-ENCRYPTION

**End-to-end encrypted messaging in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `vodozemac`, `matrix-sdk-crypto`, `olm-sys`, `openmls_rust_crypto`, `openmls_basic_credential` or `mls-rs-crypto-rustcrypto`.

**Why:** These crates implement end-to-end encryption outside the module: Matrix's Olm and Megolm (vodozemac and matrix-sdk-crypto in pure Rust, olm-sys in C), and pure-Rust backends for MLS.

**Fix, with `fips-aws-lc`:** For MLS, use mls-rs with mls-rs-crypto-awslc's fips feature and an approved cipher suite. Olm and Megolm use Curve25519 and Ed25519 from no validated module: turn end-to-end encryption off (matrix-sdk's e2e-encryption feature), or waive this rule with your assessor's agreement.

**Fix, with `fips-openssl`:** For MLS, use mls-rs with mls-rs-crypto-openssl and an approved cipher suite. Olm and Megolm use Curve25519 and Ed25519 from no validated module: turn end-to-end encryption off (matrix-sdk's e2e-encryption feature), or waive this rule with your assessor's agreement.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://www.rfc-editor.org/rfc/rfc9420>

Checked 2026-12-24 against `vodozemac@0.12.0`, `matrix-sdk-crypto@0.21.0`, `olm-sys@1.3.2`, `openmls_rust_crypto@0.6.0`, `openmls_basic_credential@0.6.0`, `mls-rs-crypto-rustcrypto@0.24.0`, `mls-rs-crypto-awslc@0.28.2` and `mls-rs-crypto-openssl@0.23.0`.

### FIPS-PROTOCOL-SECRET-SERVICE

**Desktop keyring sessions**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `crypto-rust` of `secret-service`, feature `crypto-openssl` of `secret-service`, feature `crypto-rust` of `dbus-secret-service`, feature `crypto-openssl` of `dbus-secret-service`, feature `native_crypto` of `oo7`, feature `openssl_crypto` of `oo7` for review.

**Why:** These clients encrypt secrets on their way to the desktop's keyring with a key from 1024-bit Diffie-Hellman, too short for FIPS 140, computed with plain big-number arithmetic. Their OpenSSL features move only the cipher and key derivation to OpenSSL.

**Fix:** The session only crosses the local D-Bus: open it unencrypted (EncryptionType::Plain; dbus-secret-service builds without either feature for that), and don't count its encryption as protection. Or keep secrets elsewhere, such as in a file the module encrypts.

**Notes:**

- With `keyring`, `zbus-secret-service-keyring-store` or `dbus-secret-service-keyring-store`: keyring's Secret Service stores always open an encrypted session. Its linux-keyutils store keeps secrets in the kernel's keyring and uses no cryptography.
- With `oo7`: oo7 also encrypts its own keyring file, with AES-CBC and a key from PBKDF2.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://specifications.freedesktop.org/secret-service/latest/transfer-secrets.html>

Checked 2026-12-24 against `secret-service@6.0.0`, `dbus-secret-service@4.2.1`, `oo7@0.7.3`, `keyring@4.2.0`, `zbus-secret-service-keyring-store@1.0.1`, `dbus-secret-service-keyring-store@1.1.0` and `linux-keyutils-keyring-store@1.0.0`.

### FIPS-PROTOCOL-PKCS12

**PKCS#12 key stores in pure Rust**: standard tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `p12-keystore` or `p12` for review.

**Why:** Decrypts PKCS#12 key stores (private keys protected with PBKDF2 or scrypt and 3DES or AES-CBC) with pure-Rust crates, outside the module.

**Fix:** Decide whether a PKCS#12 key store can be loaded. Load keys from PEM or PKCS#8 files the module decrypts, or, where no PKCS#12 key store is ever configured, waive this rule with that reason.

**Notes:**

- With `tcp-stream`, `lapin`, `amq-protocol` or `amq-protocol-tcp`: lapin's rustls feature always links p12-keystore through tcp-stream, which uses it only for a PKCS#12 identity you configure.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `p12-keystore@0.2.1` and `lapin@4.13.0`.

### FIPS-PROTOCOL-COOKIES

**Signed and private cookies**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `private` of `cookie`, feature `signed` of `cookie`.

**Why:** cookie's private and signed features encrypt (AES-GCM) and sign (HMAC-SHA-256) session cookies with pure-Rust crates, outside the module.

**Fix:** Keep session state on the server behind a random session ID from the module, or encrypt and sign cookies yourself with the module.

**Notes:**

- With `actix-web`: actix-web's secure-cookies feature enables both.
- With `axum-extra`: axum-extra's cookie-private and cookie-signed features enable them.
- With `rocket`: rocket's secrets feature enables private cookies.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-11-30 against `cookie@0.18.1`, `cookie@0.19.0-rc.0`, `actix-web@4.20.0` and `axum-extra@0.12.6`.

### FIPS-FORMAT-ARCHIVES

**Encrypted archives**: strict tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags feature `aes-crypto` of `zip`, feature `aes256` of `sevenz-rust2`, feature `aes256` of `sevenz-rust` for review.

**Why:** With this feature, on by default in zip and sevenz-rust2, the crate can read and write encrypted archives, with pure-Rust aes and, for the key, pbkdf2 or sha2, outside the module. Most programs never use it.

**Fix:** Turn the feature off (for zip, default features off and the compression features you use on) if the program never handles encrypted archives. If it does, encrypt with the module instead, or waive this rule with that decision.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `zip@9.10.0`, `sevenz-rust2@0.29.0` and `sevenz-rust@0.6.1`.

### FIPS-FORMAT-DOCUMENTS

**Encrypted documents, tables and database files**: strict tier, review, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Flags `lopdf`, `pdf_oxide`, `office-crypto`, `umya-spreadsheet`, `iceberg` or `turso_core` for review.

**Why:** The crate can read or write encrypted files (PDF, Office documents, Iceberg tables, Turso databases) with pure-Rust crates, outside the module, and links them whether or not the program uses encryption. Most programs never do.

**Fix:** Decide whether the program can meet an encrypted file. If it never encrypts or decrypts one, waive this rule for the crate with that reason. If it does, encrypt whole files with the module instead.

**Notes:**

- With `pdf_oxide`: pdf_oxide's fips feature adds a provider on aws-lc-rs, which the program must install at startup with set_provider; its pure-Rust provider stays the default.
- With `printpdf`: printpdf writes PDFs with lopdf.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `lopdf@0.48.0`, `pdf_oxide@0.3.78`, `office-crypto@0.4.0`, `umya-spreadsheet@3.1.1`, `iceberg@0.11.0`, `turso_core@0.8.4` and `printpdf@0.14.0`.

### FIPS-PRIMITIVE-SYMMETRIC

**Pure-Rust block ciphers and their modes**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2`, `rc4`, `ecb`, `cts`, `cfb8`, `block-modes`, `aes-soft`, `aesni`, `aes-ctr`, `libaes`, `soft-aes`, `aegis`, `ascon-aead`, `xaes-256-gcm`, `deoxys`, `mgm`, `fpe`, `aria`, `belt-block`, `cast6`, `gift-cipher`, `idea`, `kuznyechik`, `magma`, `rc5`, `rc6`, `serpent`, `speck-cipher`, `threefish` or `xtea`.

**Why:** A pure-Rust implementation of a block cipher or cipher mode, outside the module.

**Fix:** Encrypt with the module. If the crate protects nothing, waive the rule with that reason, scoped with via to the crate that uses it.

**Notes:**

- With `dimpl`: dimpl, str0m's DTLS library, computes its AES-CCM cipher suites with these crates, also with its aws-lc-rs feature, and the rest with AWS-LC: leave those suites out.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

Checked 2026-12-24 against `aes@0.9.4`, `aes-gcm@0.11.1`, `cbc@0.2.1`, `ctr@0.10.1`, `des@0.9.0`, `ecb@0.2.1`, `block-modes@0.9.1`, `aes-soft@0.99.99`, `aesni@0.99.99`, `libaes@0.7.0`, `aegis@0.9.22`, `ascon-aead@0.6.1`, `idea@0.6.0` and `dimpl@0.9.0`.

### FIPS-PRIMITIVE-CHACHA

**ChaCha20, Salsa20, Poly1305 and other stream ciphers**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `crypto_box`, `crypto_secretbox`, `c2-chacha`, `chacha`, `chacha20-poly1305`, `chacha20-poly1305-aead`, `hc-256` or `rabbit`.

**Why:** ChaCha20, Salsa20, HC-256, Rabbit and Poly1305 aren't FIPS-approved algorithms, and these crates are outside the module.

**Fix:** Use an approved algorithm, such as AES-GCM, from the module. If the crate protects nothing, waive the rule with that reason, scoped with via to the crate that uses it.

**Notes:**

- With `rand` or `rand_core`: rand's StdRng and ThreadRng run ChaCha12 (from chacha20 since rand 0.10, rand_chacha before), which isn't an approved DRBG. Keys, nonces, tokens and session IDs must come from the module (aws_lc_rs::rand or openssl::rand); if rand only makes values that protect nothing, waive with via rand.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/rand/latest/rand/rngs/struct.StdRng.html>

Checked 2026-12-24 against `chacha20@0.10.2`, `chacha20poly1305@0.11.0`, `rand@0.10.4`, `c2-chacha@0.3.3`, `chacha@0.4.0` and `chacha20-poly1305@0.3.0`.

### FIPS-PRIMITIVE-RANDOM

**Random numbers outside the module**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `getrandom`, `rand_chacha`, `rand_hc`, `rand_os`, `rand_jitter`, `rdrand` or `hmac-drbg`.

**Why:** getrandom and rand_os read the operating system's random numbers, rdrand the processor's and rand_jitter timing noise, and rand_chacha, rand_hc and hmac-drbg generate them in Rust: none is the module's approved random bit generator, which keys, nonces and other secrets must come from.

**Fix:** Draw secrets from the module (aws_lc_rs::rand or openssl::rand). Where a crate only makes values that protect nothing, such as hash seeds, waive the rule with that reason, scoped with via to that crate.

**Notes:**

- With `rand` or `rand_core`: rand's StdRng and ThreadRng run ChaCha12 (from chacha20 since rand 0.10, rand_chacha before), which isn't an approved DRBG. Keys, nonces, tokens and session IDs must come from the module (aws_lc_rs::rand or openssl::rand); if rand only makes values that protect nothing, waive with via rand.
- With `rand`, `rand_core`, `uuid`, `ahash` or `tempfile`: Most crates read getrandom for values that protect nothing, such as hash seeds, temporary file names and random UUIDs; waive with via them where that holds.
- With `const-random-macro`: const-random-macro draws random constants while the program is compiled, usually ahash's hash seeds: a build-time value that protects nothing.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `getrandom@0.4.3`, `getrandom@0.3.4`, `rand_chacha@0.10.0`, `rand@0.10.4`, `uuid@1.29.3`, `ahash@0.8.15`, `tempfile@3.27.0`, `rand_hc@0.5.1`, `rand_os@0.2.2`, `rand_jitter@0.6.1`, `rdrand@0.9.0` and `hmac-drbg@0.3.0`.

### FIPS-PRIMITIVE-RSCRYPTO

**Cryptographic features of rscrypto**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `aegis256` of `rscrypto`, feature `aes-gcm` of `rscrypto`, feature `aes-gcm-siv` of `rscrypto`, feature `aes-siv` of `rscrypto`, feature `argon2` of `rscrypto`, feature `ascon-aead` of `rscrypto`, feature `ascon-hash` of `rscrypto`, feature `blake2b` of `rscrypto`, feature `blake2s` of `rscrypto`, feature `blake3` of `rscrypto`, feature `chacha20-rng` of `rscrypto`, feature `chacha20poly1305` of `rscrypto`, feature `ecdsa-p256` of `rscrypto`, feature `ecdsa-p384` of `rscrypto`, feature `ed25519` of `rscrypto`, feature `hkdf` of `rscrypto`, feature `hmac` of `rscrypto`, feature `hmac-sha3` of `rscrypto`, feature `hpke` of `rscrypto`, feature `kmac` of `rscrypto`, feature `ml-dsa` of `rscrypto`, feature `ml-kem` of `rscrypto`, feature `os-entropy` of `rscrypto`, feature `p256-ecdh` of `rscrypto`, feature `p384-ecdh` of `rscrypto`, feature `pbkdf2` of `rscrypto`, feature `poly1305` of `rscrypto`, feature `rsa` of `rscrypto`, feature `scrypt` of `rscrypto`, feature `sha2` of `rscrypto`, feature `sha3` of `rscrypto`, feature `slh-dsa` of `rscrypto`, feature `websocket-sha1` of `rscrypto`, feature `x-wing` of `rscrypto`, feature `x25519` of `rscrypto`, feature `xchacha20poly1305` of `rscrypto`.

**Why:** These features enable cryptographic implementations or entropy sources in rscrypto outside the selected module.

**Fix:** Use the selected module for security operations. If the enabled features only serve a non-security use, record that decision in a scoped waiver.

References: <https://docs.rs/crate/rscrypto/0.16.1/source/Cargo.toml>

Checked 2026-12-31 against `rscrypto@0.16.1`.

### FIPS-PRIMITIVE-HASH

**Hash functions outside the module**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger`, `streebog`, `sha-1`, `sha1-checked`, `sha1collisiondetection`, `sha1dc`, `sha1-asm`, `sha2-asm`, `sha2-const`, `sha2-const-stable`, `sha3-asm`, `keccak`, `keccak-asm`, `keccak-const`, `tiny-keccak`, `shake`, `cshake`, `k12`, `blake2b_simd`, `blake2s_simd`, `blake2-rfc`, `blake2b-rs`, `ascon-hash`, `belt-hash`, `fsb`, `gost94`, `groestl`, `jh`, `md2`, `shabal`, `skein` or `bitcoin_hashes`.

**Why:** A hash function in Rust, assembly or C, outside the module.

**Fix:** Hash with the module for any security purpose. Hashing for something else, such as a cache key, a content checksum or a protocol identifier, doesn't need a validated module: waive the rule with that reason, scoped with via to the crate that does it.

**Notes:**

- With `postgres-protocol` or `sqlx-postgres`: PostgreSQL password authentication (SCRAM-SHA-256, MD5): a security use, which FIPS-AUTH-POSTGRES-SCRAM covers. A waiver of that rule doesn't cover hashes something else uses too.
- With `tokio-postgres-rustls`: tokio-postgres-rustls hashes the server's certificate (SHA-256, -384 or -512) for SCRAM channel binding: part of password authentication.
- With `redis`: redis hashes Lua scripts with SHA-1 to name them for EVALSHA: an identifier, not a security use.
- With `uuid`: uuid's v5 feature hashes names with SHA-1 to make UUIDs: an identifier, not a security use.
- With `tungstenite`: tungstenite computes the WebSocket handshake's Sec-WebSocket-Accept with SHA-1, which RFC 6455 defines as a check that the server speaks WebSocket, not a security function.
- With `aws-smithy-checksums`: aws-smithy-checksums computes S3 content checksums (MD5, SHA-1, SHA-256): integrity checks against corruption.
- With `sqlx-core` or `sqlx`: sqlx hashes migrations with SHA-384 (sha2) to detect changed migrations: a checksum.
- With `oauth2`: oauth2 hashes PKCE code verifiers with SHA-256 (sha2), which is part of authorization: a security use.
- With `async-openai`: async-openai's webhook feature verifies webhook signatures with HMAC-SHA-256: a security use.
- With `const-random-macro`: const-random-macro hashes while the program is compiled, to make random constants, usually ahash's hash seeds: a build-time value that protects nothing.
- With `gix-hash`: gix names git objects by their SHA-1 (with collision detection) or SHA-256 hash, as git does: an identifier that git's format sets.
- With `aws-config`: aws-config's sso feature names its cached token files by a SHA-1 hash: an identifier, not a security use.
- With `google-cloud-storage`: google-cloud-storage hashes the request a signed URL stands for with SHA-256, which is part of the signature: a security use, if the program signs URLs.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/crate/bitcoin_hashes/1.2.0/source/Cargo.toml>

Checked 2026-12-24 against `sha2@0.11.2`, `sha1@0.11.0`, `sha1_smol@1.0.1`, `md-5@0.11.0`, `blake3@1.8.8`, `sha-1@0.10.1`, `sha1-checked@0.10.0`, `sha1dc@0.1.5`, `keccak@0.2.4`, `keccak-asm@0.1.9`, `tiny-keccak@2.0.2`, `shake@0.1.0`, `blake2b_simd@1.0.5`, `blake2-rfc@0.2.18`, `gix-hash@0.29.0`, `const-random-macro@0.1.18`, `aws-config@1.15.0`, `google-cloud-storage@1.23.0` and `bitcoin_hashes@1.2.0`.

### FIPS-PRIMITIVE-MAC-KDF

**Pure-Rust MACs and key derivation**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `hmac`, `cmac`, `hkdf`, `pbkdf2`, `hmac-sha256`, `hmac-sha512`, `hmac-sha1-compact`, `pmac`, `cbc-mac`, `concat-kdf`, `kbkdf`, `ansi-x963-kdf` or `one-step-kdf`.

**Why:** A pure-Rust MAC or key derivation function, outside the module. hmac-sha256, hmac-sha512 and hmac-sha1-compact also have their hash functions of their own.

**Fix:** Use HMAC, HKDF or PBKDF2 from the module.

**Notes:**

- With `rsa`, `ecdsa` or `rfc6979`: Deterministic ECDSA and RSA use HMAC internally; this is part of the signature crate it's beneath.
- With `async-openai`, `octocrab`, `svix`, `standardwebhooks`, `slack-morphism` or `async-stripe`: The client verifies webhook signatures with HMAC-SHA-256: a security use, if the program receives webhooks.
- With `pkcs5`: pkcs5 derives the key of a password-protected PKCS#8 private key, and decrypts it: a security use, if such a key can be loaded.
- With `aws-sdk-s3`: aws-sdk-s3 makes the keys of its in-memory S3 Express session cache with HMAC-SHA-256, not to sign anything. Requests are signed by aws-sigv4 (FIPS-AUTH-AWS-SIGV4).
- With `libsystemd`: libsystemd derives application-specific machine IDs with HMAC-SHA-256, as systemd does: an identifier.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `hmac@0.13.0`, `hkdf@0.13.0`, `pbkdf2@0.13.0`, `hmac-sha256@1.1.17`, `hmac-sha512@1.1.15`, `hmac-sha1-compact@1.1.10`, `concat-kdf@0.1.0`, `kbkdf@0.0.1`, `aws-sdk-s3@1.166.0`, `octocrab@0.55.6`, `svix@2.11.2`, `standardwebhooks@1.4.2`, `async-openai@0.43.0` and `pkcs5@0.8.1`.

### FIPS-PRIMITIVE-PASSWORD-HASHING

**Password hashing**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `argon2`, `bcrypt`, `scrypt`, `balloon-hash`, `rust-argon2`, `argon2rs`, `bcrypt-pbkdf`, `yescrypt`, `sha-crypt` or `pwhash`.

**Why:** Argon2, bcrypt, scrypt, yescrypt, SHA-crypt and balloon hashing aren't FIPS-approved password-based key derivation, and these crates are outside the module.

**Fix:** Derive and verify password hashes with PBKDF2 from the module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/crate/password-hash/0.6.1/source/Cargo.toml>

Checked 2026-12-24 against `argon2@0.6.0`, `bcrypt@0.19.3`, `scrypt@0.12.0`, `rust-argon2@3.0.0`, `bcrypt-pbkdf@0.11.0`, `yescrypt@0.1.0`, `sha-crypt@0.6.0`, `pwhash@1.0.0` and `password-hash@0.6.1`.

### FIPS-PRIMITIVE-PUBLIC-KEY

**Public-key cryptography outside the module**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448`, `cx448`, `p192`, `bp256`, `bp384`, `secp256k1`, `secp256k1-sys`, `libsecp256k1`, `curve25519-dalek-ng`, `ed25519-consensus`, `ed25519-zebra`, `schnorrkel`, `minimal-ed448`, `hpke`, `blst`, `bls12_381`, `opaque-ke`, `voprf`, `spake2` or `srp`.

**Why:** An implementation of signatures, key agreement or public-key encryption outside the module, in Rust, or in C for secp256k1-sys and blst.

**Fix:** Sign, verify and agree on keys with the module.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

Checked 2026-12-24 against `rsa@0.10.0`, `p256@0.14.0`, `ed25519-dalek@3.0.0`, `curve25519-dalek@5.1.0`, `x25519-dalek@3.0.0`, `secp256k1@0.33.1`, `secp256k1-sys@0.14.1`, `libsecp256k1@0.7.2`, `ed25519-zebra@5.0.1`, `schnorrkel@0.11.5`, `hpke@0.15.3`, `blst@0.3.17`, `opaque-ke@4.0.1` and `spake2@0.4.0`.

### FIPS-PRIMITIVE-POST-QUANTUM

**Pure-Rust post-quantum cryptography**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto`, `pqcrypto-*`, `fips203`, `fips204`, `fips205`, `x-wing`, `fn-dsa`, `fn-dsa-*`, `pqc_kyber`, `safe_pqc_kyber`, `pqc_kyber_kyberslash`, `kyberlib`, `pqc_dilithium`, `crystals-dilithium`, `classic-mceliece-rust`, `frodo-kem`, `frodo-kem-rs`, `hbs-lms`, `hqc-kem` or `sntrup-kem`. Excludes `pqcrypto-traits`.

**Why:** A pure-Rust (or PQClean) implementation of a post-quantum algorithm, outside the module. fips203, fips204 and fips205 are named after the standards they implement, not validated against FIPS 140.

**Fix:** Use ML-KEM and ML-DSA from the module where it offers them.

Covers `FIPS-PRIMITIVE-*` findings that only its own findings bring in.

References: <https://docs.rs/crate/pqcrypto-traits/0.3.5/source/Cargo.toml>

Checked 2026-12-24 against `ml-kem@0.3.4`, `ml-dsa@0.1.2`, `fips203@0.5.0`, `fips204@0.5.2`, `fips205@0.5.0`, `x-wing@0.1.1`, `fn-dsa@0.4.0`, `pqc_kyber@0.7.1`, `classic-mceliece-rust@3.1.0`, `hbs-lms@0.1.1` and `pqcrypto-traits@0.3.5`.
