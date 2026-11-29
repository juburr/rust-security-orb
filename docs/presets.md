# Dependency Graph Presets

<!-- Generated from src/scripts/lib/tree_presets.json by tests/presets_doc.sh: edit the catalog, then run
     bash tests/presets_doc.sh > docs/presets.md -->

A preset is a set of named rules that [`tree_forbid`](../README.md#rust-securitytree_forbid) checks against the dependency graph `cargo tree` resolves, besides its own `forbidden_packages` and `forbidden_features`. Each rule has an ID, which the log, the JSON report, JUnit and the run record name, a reason, and a fix. `preset_tier: standard` checks the standard rules; `strict` adds the strict ones. A violation you accept goes in `preset_waivers`, by rule ID, with its reason (see [Check a FIPS 140 Build's Cryptography](../README.md#check-a-fips-140-builds-cryptography)).

Rule IDs name a family: `FIPS-BACKEND-*` forbid other cryptographic libraries and rustls providers, `FIPS-BUILD-*` require the module's FIPS build and a validated version, `FIPS-AUTH-*` flag clients that authenticate, sign or verify in pure Rust, and `FIPS-PROTOCOL-*` security protocols and formats in pure Rust, all in the standard tier; `FIPS-PRIMITIVE-*` forbid pure-Rust algorithms, which are often not a security use, in the strict tier. A forbidden crate that only other forbidden crates bring in is reported as covered by them, not as a violation of its own. A rule's notes are shown with a violation when the client they name is above it in the graph.

A preset checks which crates and features a build links, not how the program uses them. Passing is evidence for an assessment, not a FIPS 140 validation.

| Preset | Title | Revision | Rules (standard) | Rules (strict) |
| --- | --- | --- | --- | --- |
| [`fips-aws-lc`](#fips-aws-lc) | FIPS 140 with AWS-LC | 1 | 27 | 34 |
| [`fips-openssl`](#fips-openssl) | FIPS 140 with OpenSSL | 1 | 24 | 31 |

## fips-aws-lc

**FIPS 140 with AWS-LC**, revision 1.

For builds whose cryptography comes from AWS-LC's FIPS module, through aws-lc-rs with its fips feature, usually as rustls's crypto provider. The standard tier forbids other cryptographic libraries and rustls providers, requires the FIPS builds of aws-lc-rs and rustls and a validated module version, and flags well-known clients that authenticate, sign or encrypt with pure-Rust code. The strict tier also forbids pure-Rust cryptographic primitives.

What passing doesn't show:

- A dependency graph shows what is linked, not how it is used: it can't tell whether the program selects the FIPS provider at run time, or whether a crate it permits is used for a security purpose. Check aws_lc_rs::try_fips_mode() and ClientConfig::fips() or ServerConfig::fips() at startup.
- As of November 2026, the AWS-LC-FIPS 2.0 and 3.x modules are validated and 4.x, which aws-lc-rs 1.18 and newer build, is in process (FIPS-BUILD-AWS-LC-VALIDATED). Which exact AWS-LC version a certificate covers is in its security policy.
- With aws-lc-rs's fips feature, aws-lc-sys (AWS-LC's non-FIPS build) can stay in the graph beside aws-lc-fips-sys, so this preset doesn't forbid it. Inspect the shipped binary to confirm which module it links.
- C libraries that -sys crates link, such as libpq, librdkafka, libssh2 and libcurl, do their own cryptography: the graph shows only their -sys crates.
- The preset names the rustls providers and libraries it knows. An unlisted one is only caught at run time, by ClientConfig::fips().
- Passing is evidence for an assessment, not a FIPS 140 validation of the build.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring`, `boring-sys`, `tokio-boring` or `hyper-boring`. |
| [`FIPS-BACKEND-OPENSSL`](#fips-backend-openssl) | Forbids `openssl` or `openssl-sys`. |
| [`FIPS-BACKEND-NATIVE-TLS`](#fips-backend-native-tls) | Forbids `native-tls`. |
| [`FIPS-BACKEND-RUSTLS-PROVIDERS`](#fips-backend-rustls-providers) | Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-wolfcrypt-provider`, `boring-rustls-provider`, `botan-crypto-provider` or `rustls-pure`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable` or `dryoc`. |
| [`FIPS-BACKEND-OTHER`](#fips-backend-other) | Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys` or `rust-crypto`. |
| [`FIPS-BUILD-AWS-LC-RS`](#fips-build-aws-lc-rs) | Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph. |
| [`FIPS-BUILD-RUSTLS`](#fips-build-rustls) | Requires feature `fips` of `rustls`, wherever that crate is in the graph. |
| [`FIPS-BUILD-AWS-LC-VALIDATED`](#fips-build-aws-lc-validated) | Forbids `aws-lc-fips-sys` at versions `>=0.14`. |
| [`FIPS-BUILD-OPENSSL-VENDORED`](#fips-build-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-AUTH-POSTGRES-SCRAM`](#fips-auth-postgres-scram) | Forbids `postgres-protocol` or `sqlx-postgres`. |
| [`FIPS-AUTH-MYSQL`](#fips-auth-mysql) | Forbids `mysql_common` or `sqlx-mysql`. |
| [`FIPS-AUTH-MONGODB`](#fips-auth-mongodb) | Forbids `mongodb`. |
| [`FIPS-AUTH-NATS-NKEYS`](#fips-auth-nats-nkeys) | Forbids `nkeys`. |
| [`FIPS-AUTH-AWS-SIGV4`](#fips-auth-aws-sigv4) | Forbids `aws-sigv4`. |
| [`FIPS-AUTH-NTLM-KERBEROS`](#fips-auth-ntlm-kerberos) | Forbids `winauth` or `sspi`. |
| [`FIPS-AUTH-JWT-RUST-CRYPTO`](#fips-auth-jwt-rust-crypto) | Forbids feature `rust_crypto` of `jsonwebtoken`. |
| [`FIPS-AUTH-JWT-SIMPLE`](#fips-auth-jwt-simple) | Forbids `jwt-simple`. |
| [`FIPS-AUTH-OIDC`](#fips-auth-oidc) | Forbids `openidconnect`. |
| [`FIPS-AUTH-WEBAUTHN`](#fips-auth-webauthn) | Forbids `webauthn-rs-core`. |
| [`FIPS-PROTOCOL-SSH`](#fips-protocol-ssh) | Forbids `russh` or `thrussh`. |
| [`FIPS-PROTOCOL-OPENPGP`](#fips-protocol-openpgp) | Forbids `pgp` or `sequoia-openpgp`. |
| [`FIPS-PROTOCOL-AGE`](#fips-protocol-age) | Forbids `age` or `age-core`. |
| [`FIPS-PROTOCOL-NOISE`](#fips-protocol-noise) | Forbids `snow`. |
| [`FIPS-PROTOCOL-PKCS12`](#fips-protocol-pkcs12) | Forbids `p12-keystore` or `p12`. |
| [`FIPS-PROTOCOL-COOKIES`](#fips-protocol-cookies) | Forbids feature `private` of `cookie`, feature `signed` of `cookie`. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2` or `rc4`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `rand_chacha`, `crypto_box` or `crypto_secretbox`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger` or `streebog`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt`, `password-hash` or `balloon-hash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448` or `cx448`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`. |

## fips-openssl

**FIPS 140 with OpenSSL**, revision 1.

For builds that use the system's OpenSSL with its FIPS provider, through the openssl crate, native-tls (which uses OpenSSL on Linux) or rustls with the rustls-openssl provider. The standard tier forbids other cryptographic libraries and rustls providers and an OpenSSL compiled into the build, requires an OpenSSL provider wherever rustls is linked, and flags well-known clients that authenticate, sign or encrypt with pure-Rust code. The strict tier also forbids pure-Rust cryptographic primitives.

What passing doesn't show:

- Whether OpenSSL loads its FIPS provider is run-time configuration (openssl fipsinstall and openssl.cnf, or the system's FIPS mode), which no dependency graph shows. The provider must be a validated version, such as 3.1.2 (certificate #4985) or 3.5.9 (#5586) as of November 2026.
- native-tls uses OpenSSL on Linux, but the platform's own TLS library on Windows and Apple platforms. With target all, those targets' dependencies are in the graph too; this preset doesn't judge them.
- C libraries that -sys crates link, such as libpq, librdkafka, libssh2 and libcurl, do their cryptography with the system's OpenSSL, which is fine when it runs the FIPS provider: the graph can't tell.
- The preset names the rustls providers and libraries it knows. An unlisted one is only caught at run time, by ClientConfig::fips().
- Passing is evidence for an assessment, not a FIPS 140 validation of the build.

### Standard tier

| Rule | Checks |
| --- | --- |
| [`FIPS-BACKEND-RING`](#fips-backend-ring) | Forbids `ring`. |
| [`FIPS-BACKEND-BORINGSSL`](#fips-backend-boringssl) | Forbids `boring`, `boring-sys`, `tokio-boring` or `hyper-boring`. |
| [`FIPS-BACKEND-AWS-LC`](#fips-backend-aws-lc) | Forbids `aws-lc-rs`, `aws-lc-sys` or `aws-lc-fips-sys`. |
| [`FIPS-BACKEND-RUSTLS-PROVIDERS`](#fips-backend-rustls-providers) | Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-wolfcrypt-provider`, `boring-rustls-provider`, `botan-crypto-provider` or `rustls-pure`. |
| [`FIPS-BACKEND-LIBSODIUM`](#fips-backend-libsodium) | Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable` or `dryoc`. |
| [`FIPS-BACKEND-OTHER`](#fips-backend-other) | Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys` or `rust-crypto`. |
| [`FIPS-BUILD-OPENSSL-VENDORED`](#fips-build-openssl-vendored) | Forbids `openssl-src`. |
| [`FIPS-BUILD-RUSTLS-OPENSSL-PROVIDER`](#fips-build-rustls-openssl-provider) | Requires `rustls-openssl` whenever `rustls` is in the graph. |
| [`FIPS-AUTH-POSTGRES-SCRAM`](#fips-auth-postgres-scram) | Forbids `postgres-protocol` or `sqlx-postgres`. |
| [`FIPS-AUTH-MYSQL`](#fips-auth-mysql) | Forbids `mysql_common` or `sqlx-mysql`. |
| [`FIPS-AUTH-MONGODB`](#fips-auth-mongodb) | Forbids `mongodb`. |
| [`FIPS-AUTH-NATS-NKEYS`](#fips-auth-nats-nkeys) | Forbids `nkeys`. |
| [`FIPS-AUTH-AWS-SIGV4`](#fips-auth-aws-sigv4) | Forbids `aws-sigv4`. |
| [`FIPS-AUTH-NTLM-KERBEROS`](#fips-auth-ntlm-kerberos) | Forbids `winauth` or `sspi`. |
| [`FIPS-AUTH-JWT-RUST-CRYPTO`](#fips-auth-jwt-rust-crypto) | Forbids feature `rust_crypto` of `jsonwebtoken`. |
| [`FIPS-AUTH-JWT-SIMPLE`](#fips-auth-jwt-simple) | Forbids `jwt-simple`. |
| [`FIPS-AUTH-OIDC`](#fips-auth-oidc) | Forbids `openidconnect`. |
| [`FIPS-AUTH-WEBAUTHN`](#fips-auth-webauthn) | Forbids `webauthn-rs-core`. |
| [`FIPS-PROTOCOL-SSH`](#fips-protocol-ssh) | Forbids `russh` or `thrussh`. |
| [`FIPS-PROTOCOL-OPENPGP`](#fips-protocol-openpgp) | Forbids `pgp` or `sequoia-openpgp`. |
| [`FIPS-PROTOCOL-AGE`](#fips-protocol-age) | Forbids `age` or `age-core`. |
| [`FIPS-PROTOCOL-NOISE`](#fips-protocol-noise) | Forbids `snow`. |
| [`FIPS-PROTOCOL-PKCS12`](#fips-protocol-pkcs12) | Forbids `p12-keystore` or `p12`. |
| [`FIPS-PROTOCOL-COOKIES`](#fips-protocol-cookies) | Forbids feature `private` of `cookie`, feature `signed` of `cookie`. |

### Strict tier (with `preset_tier: strict`, besides the standard rules)

| Rule | Checks |
| --- | --- |
| [`FIPS-PRIMITIVE-SYMMETRIC`](#fips-primitive-symmetric) | Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2` or `rc4`. |
| [`FIPS-PRIMITIVE-CHACHA`](#fips-primitive-chacha) | Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `rand_chacha`, `crypto_box` or `crypto_secretbox`. |
| [`FIPS-PRIMITIVE-HASH`](#fips-primitive-hash) | Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger` or `streebog`. |
| [`FIPS-PRIMITIVE-MAC-KDF`](#fips-primitive-mac-kdf) | Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`. |
| [`FIPS-PRIMITIVE-PASSWORD-HASHING`](#fips-primitive-password-hashing) | Forbids `argon2`, `bcrypt`, `scrypt`, `password-hash` or `balloon-hash`. |
| [`FIPS-PRIMITIVE-PUBLIC-KEY`](#fips-primitive-public-key) | Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448` or `cx448`. |
| [`FIPS-PRIMITIVE-POST-QUANTUM`](#fips-primitive-post-quantum) | Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`. |

## Rules

### FIPS-BACKEND-RING

**ring**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ring`.

**Why:** ring implements its own cryptography and has no FIPS 140 validation.

**Fix, with `fips-aws-lc`:** Switch the crate that depends on ring to its aws-lc-rs backend: the notes below cover common clients, and cargo tree -e features -i ring shows which feature brings it in. Then declare rustls (and aws-lc-rs) among your own dependencies with the fips feature: Cargo builds one rustls 0.23 for the whole graph, so every crate that uses it gets the FIPS build.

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
- With `mongodb` (`fips-aws-lc`): mongodb's rustls-tls feature uses ring: use rustls-tls-aws-lc instead (with default features off).
- With `mongodb` (`fips-openssl`): mongodb's rustls-tls feature uses ring: use openssl-tls instead (with default features off).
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
- With `aws-smithy-http-client`, `aws-smithy-runtime` or `aws-config`: The AWS SDK's default rustls feature builds its legacy client on rustls 0.21 and ring. Turn off the SDK crates' default features, enable default-https-client and rt-tokio, add aws-smithy-http-client with rustls-aws-lc-fips, and build the HTTP client with tls::Provider::rustls(CryptoMode::AwsLcFips).
- With `octocrab` (`fips-aws-lc`): octocrab's default features include rustls-ring: turn them off and enable rustls and rustls-aws-lc-rs.
- With `rocket`: rocket's tls feature uses ring; put TLS in front of it (a FIPS-built proxy or load balancer) instead.
- With `poem`: poem's acme features use ring and rcgen's ring backend.
- With `instant-acme` or `rustls-acme` (`fips-aws-lc`): Use the crate's aws-lc-rs (or fips) feature instead of ring, with default features off.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

### FIPS-BACKEND-BORINGSSL

**BoringSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `boring`, `boring-sys`, `tokio-boring` or `hyper-boring`.

**Why:** BoringSSL is a second cryptographic library beside the module this preset selects, and the boring crate's fips feature builds BoringSSL's FIPS update stream, not a validated module.

**Fix:** Use the TLS and cryptography of the selected module instead of the crate that pulls BoringSSL in.

**Notes:**

- With `jwt-simple`: jwt-simple uses BoringSSL and pure-Rust crates for its algorithms (see FIPS-AUTH-JWT-SIMPLE).
- With `lettre`: lettre's boring-tls features use BoringSSL: use tokio1-rustls with fips (fips-aws-lc) or tokio1-native-tls (fips-openssl).

References: <https://docs.rs/boring/latest/boring/>, <https://boringssl.googlesource.com/boringssl/+/HEAD/crypto/fipsmodule/FIPS.md>

### FIPS-BACKEND-OPENSSL

**OpenSSL**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `openssl` or `openssl-sys`.

**Why:** OpenSSL is a second cryptographic library beside AWS-LC: with this preset, cryptography comes from AWS-LC's FIPS module only.

**Fix:** Switch the crate that depends on OpenSSL to its rustls (aws-lc-rs) feature. If OpenSSL's FIPS provider is the module you rely on, use the fips-openssl preset instead.

**Notes:**

- With `postgres-openssl`: Use tokio-postgres-rustls with its aws-lc-rs feature instead of postgres-openssl.
- With `rdkafka` or `rdkafka-sys`: librdkafka's ssl feature links OpenSSL, and has no AWS-LC option.
- With `ssh2` or `libssh2-sys`: libssh2 does its SSH cryptography with OpenSSL.
- With `pq-sys`, `pq-src` or `diesel`: libpq (diesel's postgres backend) does its TLS and SCRAM with OpenSSL.
- With `mysqlclient-sys` or `mysqlclient-src`: libmysqlclient (diesel's mysql backend) does its TLS with OpenSSL.
- With `curl`, `curl-sys` or `isahc`: libcurl does its TLS with OpenSSL on Linux; use a rustls-based HTTP client.
- With `rustls-openssl`: rustls-openssl is the rustls provider for fips-openssl, not this preset.
- With `actix-web`, `actix-tls` or `actix-http`: actix-web's openssl feature: use rustls-0_23 instead, with rustls's fips feature.
- With `axum-server`, `poem` or `warp`: Use the framework's rustls feature instead of openssl, with rustls's fips feature.

### FIPS-BACKEND-NATIVE-TLS

**native-tls**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `native-tls`.

**Why:** native-tls uses the platform's TLS library, which is OpenSSL on Linux, not AWS-LC.

**Fix:** Switch the crate that depends on native-tls to its rustls feature, and declare rustls (and aws-lc-rs) among your own dependencies with the fips feature: Cargo builds one rustls 0.23 for the whole graph, so every crate that uses it gets the FIPS build.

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

References: <https://docs.rs/native-tls/latest/native_tls/>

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

### FIPS-BACKEND-RUSTLS-PROVIDERS

**Other rustls crypto providers**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rustls-rustcrypto`, `rustls-graviola`, `rustls-symcrypt`, `rustls-cng-crypto`, `rustls-mbedcrypto-provider`, `rustls-wolfcrypt-provider`, `boring-rustls-provider`, `botan-crypto-provider` or `rustls-pure`.

**Why:** A rustls crypto provider other than the selected module's: rustls does its cryptography with whichever provider the program installs.

**Fix, with `fips-aws-lc`:** Use rustls's own aws-lc-rs provider with its fips feature, and check ClientConfig::fips() and ServerConfig::fips() at startup.

**Fix, with `fips-openssl`:** Use rustls-openssl as the provider, and check ClientConfig::fips() and ServerConfig::fips() at startup.

References: <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>

### FIPS-BACKEND-LIBSODIUM

**libsodium**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sodiumoxide`, `libsodium-sys`, `libsodium-sys-stable` or `dryoc`.

**Why:** libsodium (and dryoc, its pure-Rust port) has no FIPS 140 validation, and most of its algorithms (XSalsa20, ChaCha20-Poly1305, X25519 sealed boxes, Argon2) aren't FIPS-approved.

**Fix:** Use FIPS-approved algorithms, such as AES-GCM and ECDH on P-256, from the selected module.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

### FIPS-BACKEND-OTHER

**Other cryptographic libraries**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `orion`, `mbedtls`, `mbedtls-sys-auto`, `botan`, `botan-sys`, `wolfssl`, `wolfssl-sys`, `nettle`, `nettle-sys`, `oqs`, `oqs-sys` or `rust-crypto`.

**Why:** A cryptographic library other than the selected module: orion, Mbed TLS, Botan, wolfSSL, Nettle, liboqs, or the unmaintained rust-crypto. None is the module this preset selects, and orion, Mbed TLS, liboqs and rust-crypto have no FIPS 140 validation at all.

**Fix:** Use the equivalent operations of the selected module.

**Notes:**

- With `sequoia-openpgp`: Sequoia's default crypto-nettle backend uses Nettle (see FIPS-PROTOCOL-OPENPGP).

References: <https://mbed-tls.readthedocs.io/en/latest/kb/generic/is-mbedtls-fips-certified/>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

### FIPS-BUILD-AWS-LC-RS

**aws-lc-rs without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `aws-lc-rs`, wherever that crate is in the graph.

**Why:** aws-lc-rs is built without its fips feature, so it uses aws-lc-sys, AWS-LC's non-FIPS build.

**Fix:** Declare aws-lc-rs among your own dependencies with the fips feature (aws-lc-rs = { version = "...", features = ["fips"] }): Cargo builds one aws-lc-rs for the whole graph, so every crate that uses it gets the FIPS build. The FIPS build needs CMake, Go and a C compiler. Check aws_lc_rs::try_fips_mode() at startup.

**Notes:**

- With `reqwest`: reqwest 0.13's rustls feature enables aws-lc-rs without fips; declaring aws-lc-rs and rustls with fips yourself makes it the FIPS build.
- With `hyper-rustls`, `tokio-rustls`, `lettre`, `rcgen`, `instant-acme` or `async-nats`: This crate has a fips feature of its own, which enables the FIPS builds it uses.
- With `quinn` or `quinn-proto`: quinn: use rustls-aws-lc-rs-fips instead of rustls-aws-lc-rs.
- With `aws-smithy-http-client`: aws-smithy-http-client: use rustls-aws-lc-fips instead of rustls-aws-lc.

References: <https://docs.rs/aws-lc-rs/latest/aws_lc_rs/>, <https://docs.rs/aws-lc-rs/latest/aws_lc_rs/fn.try_fips_mode.html>, <https://aws.github.io/aws-lc-rs/requirements/linux.html>

### FIPS-BUILD-RUSTLS

**rustls without fips**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Requires feature `fips` of `rustls`, wherever that crate is in the graph.

**Why:** rustls is built without its fips feature, so its default provider isn't restricted to FIPS-approved algorithms, and the version may have no fips feature at all (rustls before 0.22, which only uses ring).

**Fix:** Turn off rustls's default features and declare rustls (and aws-lc-rs) among your own dependencies with the fips feature: Cargo builds one rustls 0.23 for the whole graph, so every crate that uses it gets the FIPS build (rustls = { version = "0.23", default-features = false, features = ["fips", "std", "tls12"] }). Check ClientConfig::fips() and ServerConfig::fips() at startup. A rustls older than 0.23 comes from a crate that needs updating.

**Notes:**

- With `redis`: redis's rustls features choose no provider: with rustls's fips feature on, rustls uses the FIPS one.
- With `aws-smithy-http-client` or `aws-smithy-runtime`: rustls 0.21 here is the AWS SDK's legacy client: turn off the SDK crates' default features (see the note on FIPS-BACKEND-RING).

References: <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>

### FIPS-BUILD-AWS-LC-VALIDATED

**AWS-LC module without a certificate**: standard tier, in [`fips-aws-lc`](#fips-aws-lc).

Forbids `aws-lc-fips-sys` at versions `>=0.14`.

**Why:** aws-lc-fips-sys 0.14 (used by aws-lc-rs 1.18 and newer) builds AWS-LC-FIPS 4.x, which, as of November 2026, NIST lists as in process: no certificate covers it yet. AWS-LC-FIPS 2.0 (certificates #4816 and #5429, aws-lc-fips-sys 0.12) and 3.x (3.1: #5314 and #5298, aws-lc-fips-sys 0.13) are validated.

**Fix:** Until AWS-LC-FIPS 4 is validated, pin aws-lc-rs below 1.18 (aws-lc-rs = { version = ">=1.12, <1.18", features = ["fips"] }), which builds the 3.x module with aws-lc-fips-sys 0.13, and check the exact version against the certificate's security policy. If your authorizing official accepts a module in process, waive this rule with that reason.

References: <https://github.com/aws/aws-lc/blob/main/crypto/fipsmodule/FIPS.md>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5314>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5298>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/4816>, <https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5429>, <https://github.com/aws/aws-lc-rs/blob/main/aws-lc-rs/README.md>

### FIPS-BUILD-OPENSSL-VENDORED

**OpenSSL compiled into the build**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `openssl-src`.

**Why:** openssl-src compiles OpenSSL from source into the build, without its FIPS provider (enable-fips): it is never a validated build, and current openssl-src releases bundle OpenSSL 4.0, which no certificate covers.

**Fix, with `fips-aws-lc`:** Remove the dependency on OpenSSL (see FIPS-BACKEND-OPENSSL).

**Fix, with `fips-openssl`:** Turn off the vendored feature of whatever enables it (openssl, openssl-sys, native-tls, or a client's vendored-openssl or native-tls-vendored feature), so the build links the system's OpenSSL, whose FIPS provider is a validated version installed with openssl fipsinstall.

**Notes:**

- With `rdkafka` or `rdkafka-sys`: rdkafka: use its ssl feature, not ssl-vendored.
- With `reqwest`, `native-tls`, `hyper-tls`, `tokio-native-tls`, `async-openai` or `tokio-tungstenite`: Use the native-tls feature, not native-tls-vendored (or vendored).
- With `tiberius`, `lapin`, `fred`, `libssh2-sys`, `ssh2`, `git2`, `libgit2-sys` or `curl-sys`: Turn off this crate's vendored-openssl feature.

References: <https://docs.openssl.org/3.5/man7/fips_module/>, <https://github.com/alexcrichton/openssl-src-rs>

### FIPS-BUILD-RUSTLS-OPENSSL-PROVIDER

**rustls without an OpenSSL provider**: standard tier, in [`fips-openssl`](#fips-openssl).

Requires `rustls-openssl` whenever `rustls` is in the graph.

**Why:** rustls is in the graph without a crypto provider built on OpenSSL, and its built-in providers, ring and aws-lc-rs, are forbidden here.

**Fix:** Add rustls-openssl, call rustls_openssl::fips::enable() (unless openssl.cnf already loads the FIPS provider), install rustls_openssl::default_provider() as the process default before building any rustls configuration, set require_ems, and check ClientConfig::fips() and ServerConfig::fips(). Or use native-tls instead of rustls.

**Notes:**

- With `async-nats`, `quinn`, `quinn-proto` or `mongodb`: This crate builds rustls configurations with its own ring or aws-lc-rs provider, so it can't use rustls-openssl.

References: <https://docs.rs/rustls-openssl/latest/rustls_openssl/fips/index.html>, <https://docs.rs/rustls/latest/rustls/manual/_06_fips/index.html>

### FIPS-AUTH-POSTGRES-SCRAM

**PostgreSQL password authentication in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `postgres-protocol` or `sqlx-postgres`.

**Why:** tokio-postgres (through postgres-protocol) and sqlx compute PostgreSQL's SCRAM-SHA-256 and MD5 password authentication with pure-Rust sha2, hmac and md-5, outside the module, whenever they log in with a password.

**Fix, with `fips-aws-lc`:** Authenticate without a password: TLS client certificates (pg_hba.conf's cert method), or peer authentication over a Unix socket. Then waive this rule with that reason. Or waive it with your assessor's agreement.

**Fix, with `fips-openssl`:** Authenticate without a password: TLS client certificates (pg_hba.conf's cert method), or peer authentication over a Unix socket. Then waive this rule with that reason. A client built on libpq, such as diesel's postgres backend, runs SCRAM in libpq on OpenSSL instead.

References: <https://www.postgresql.org/docs/current/sasl-authentication.html>, <https://www.postgresql.org/docs/current/auth-cert.html>

### FIPS-AUTH-MYSQL

**MySQL password authentication in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `mysql_common` or `sqlx-mysql`.

**Why:** mysql_async (through mysql_common) and sqlx compute MySQL's mysql_native_password (SHA-1) and caching_sha2_password (SHA-256, and RSA with sqlx's mysql-rsa) password exchanges with pure-Rust crates, outside the module.

**Fix:** Authenticate without a client-side password exchange, such as auth_socket over a Unix socket, then waive this rule with that reason; or waive it with your assessor's agreement.

References: <https://dev.mysql.com/doc/refman/8.4/en/caching-sha2-pluggable-authentication.html>

### FIPS-AUTH-MONGODB

**MongoDB password authentication in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `mongodb`.

**Why:** The mongodb driver computes SCRAM-SHA-1 and SCRAM-SHA-256 password authentication with pure-Rust sha1, sha2, hmac, pbkdf2 and md-5, outside the module.

**Fix:** Authenticate with X.509 client certificates (MONGODB-X509) over TLS, which needs no password exchange, then waive this rule with that reason.

References: <https://www.mongodb.com/docs/manual/core/security-scram/>, <https://www.mongodb.com/docs/manual/core/security-x.509/>

### FIPS-AUTH-NATS-NKEYS

**NATS NKey authentication**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `nkeys`.

**Why:** nkeys signs NATS authentication challenges (NKeys and credentials files) with pure-Rust Ed25519 (ed25519-dalek), outside the module.

**Fix:** Build async-nats without its nkeys feature (default-features = false, with the features you use), and authenticate with TLS client certificates, or a token or user and password over TLS.

References: <https://docs.nats.io/running-a-nats-service/configuration/securing_nats/auth_intro/nkey_auth>

### FIPS-AUTH-AWS-SIGV4

**AWS request signing in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `aws-sigv4`.

**Why:** aws-sigv4 signs every AWS request (SigV4's HMAC-SHA-256, and SigV4a's ECDSA P-256) with pure-Rust hmac, sha2 and p256, outside the module. It has no feature that moves the signing into one.

**Fix:** Turn off the sigv4a feature if you don't use multi-Region access points (default features off on the SDK crates), and waive this rule with your assessor's agreement: the requests themselves travel over the module's TLS.

**Notes:**

- With `opensearch`: opensearch's aws-auth feature signs requests with aws-sigv4.
- With `mongodb`: mongodb's aws-auth feature signs with aws-sigv4.

References: <https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv.html>

### FIPS-AUTH-NTLM-KERBEROS

**NTLM and Kerberos in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `winauth` or `sspi`.

**Why:** winauth and sspi implement NTLM (and sspi Kerberos) in pure Rust. NTLM is built on MD4, MD5, HMAC-MD5 and RC4, none of them FIPS-approved.

**Fix:** Authenticate another way: SQL Server or LDAP accounts over the module's TLS, or Kerberos through the system's GSSAPI library.

**Notes:**

- With `tiberius`: tiberius's default features include winauth: turn them off and enable tds80 and the others you use.
- With `ldap3`: ldap3's ntlm feature uses sspi.

References: <https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-nlmp/b38c36ed-2804-4868-a9ff-8dd3182128e4>

### FIPS-AUTH-JWT-RUST-CRYPTO

**jsonwebtoken's pure-Rust backend**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `rust_crypto` of `jsonwebtoken`.

**Why:** jsonwebtoken's rust_crypto feature signs and verifies tokens with pure-Rust hmac, sha2, rsa, p256, p384 and ed25519-dalek, outside the module.

**Fix, with `fips-aws-lc`:** Use jsonwebtoken's aws_lc_rs feature instead (with aws-lc-rs's fips feature declared yourself).

**Fix, with `fips-openssl`:** jsonwebtoken has no OpenSSL backend: sign and verify tokens with the openssl crate, or a JOSE library built on it, such as josekit.

**Notes:**

- With `octocrab`: octocrab: use jwt-aws-lc-rs, not jwt-rust-crypto.

### FIPS-AUTH-JWT-SIMPLE

**jwt-simple**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `jwt-simple`.

**Why:** jwt-simple signs and verifies tokens with BoringSSL and pure-Rust crates (k256, p256, ed25519-compact, ml-dsa), outside the module.

**Fix, with `fips-aws-lc`:** Use jsonwebtoken with its aws_lc_rs feature.

**Fix, with `fips-openssl`:** Use the openssl crate, or a JOSE library built on it, such as josekit.

### FIPS-AUTH-OIDC

**OpenID Connect token verification in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `openidconnect`.

**Why:** openidconnect verifies ID token signatures with pure-Rust rsa, p256, p384, ed25519-dalek and hmac, outside the module.

**Fix:** Verify ID tokens with the module, such as with jsonwebtoken's aws_lc_rs feature (fips-aws-lc) or the openssl crate (fips-openssl), and keep openidconnect out of the build, or waive this rule with your assessor's agreement.

### FIPS-AUTH-WEBAUTHN

**WebAuthn verification in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `webauthn-rs-core`.

**Why:** webauthn-rs verifies passkey registrations and assertions with pure-Rust rsa, p256 and sha2, outside the module.

**Fix:** Waive this rule with your assessor's agreement, or verify assertions with the module.

### FIPS-PROTOCOL-SSH

**SSH in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `russh` or `thrussh`.

**Why:** russh implements SSH's key exchange, ciphers and signatures largely with pure-Rust crates (curve25519-dalek, ed25519-dalek, rsa, p256, aes, ctr, chacha20, poly1305, ml-kem), outside the module, even with its aws-lc-rs feature.

**Fix, with `fips-aws-lc`:** Run the system's FIPS-mode OpenSSH, or waive this rule with your assessor's agreement.

**Fix, with `fips-openssl`:** Use ssh2, which runs libssh2 on the system's OpenSSL, or the system's FIPS-mode OpenSSH.

### FIPS-PROTOCOL-OPENPGP

**OpenPGP**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `pgp` or `sequoia-openpgp`.

**Why:** OpenPGP encryption and signatures computed outside the module: rPGP (pgp) in pure Rust, and Sequoia on Nettle unless it's built on OpenSSL. OpenPGP also uses constructions FIPS 140 doesn't approve, such as CFB mode with SHA-1 integrity checks.

**Fix:** Use a FIPS-approved format with the module, such as CMS or JWE, or waive this rule with your assessor's agreement.

### FIPS-PROTOCOL-AGE

**age**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `age` or `age-core`.

**Why:** age encrypts files with X25519, ChaCha20-Poly1305, HKDF and scrypt in pure Rust: algorithms FIPS 140 doesn't approve, outside the module.

**Fix:** Encrypt with AES-GCM and ECDH on P-256 or P-384 from the module.

### FIPS-PROTOCOL-NOISE

**Noise protocol**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `snow`.

**Why:** snow implements the Noise protocol with ring and pure-Rust crates (curve25519-dalek, chacha20poly1305, blake2), outside the module.

**Fix:** Use TLS from the module instead.

### FIPS-PROTOCOL-PKCS12

**PKCS#12 key stores in pure Rust**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `p12-keystore` or `p12`.

**Why:** Decrypts PKCS#12 key stores (private keys protected with PBKDF2 or scrypt and 3DES or AES-CBC) with pure-Rust crates, outside the module.

**Fix:** Load keys from PEM or PKCS#8 files the module decrypts, or, if no PKCS#12 key store is ever configured, waive this rule with that reason.

**Notes:**

- With `tcp-stream`, `lapin`, `amq-protocol` or `amq-protocol-tcp`: lapin's rustls feature always links p12-keystore through tcp-stream, which uses it only for a PKCS#12 identity you configure.

### FIPS-PROTOCOL-COOKIES

**Signed and private cookies**: standard tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids feature `private` of `cookie`, feature `signed` of `cookie`.

**Why:** cookie's private and signed features encrypt (AES-GCM) and sign (HMAC-SHA-256) session cookies with pure-Rust crates, outside the module.

**Fix:** Keep session state on the server behind a random session ID from the module, or encrypt and sign cookies yourself with the module.

**Notes:**

- With `actix-web`: actix-web's secure-cookies feature enables both.
- With `axum-extra`: axum-extra's cookie-private and cookie-signed features enable them.
- With `rocket`: rocket's secrets feature enables private cookies.

### FIPS-PRIMITIVE-SYMMETRIC

**Pure-Rust block ciphers and their modes**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `aes`, `aes-gcm`, `aes-gcm-siv`, `aes-siv`, `aes-kw`, `ccm`, `eax`, `ocb3`, `cbc`, `ctr`, `cfb-mode`, `ofb`, `xts-mode`, `des`, `blowfish`, `twofish`, `camellia`, `cast5`, `sm4`, `rc2` or `rc4`.

**Why:** A pure-Rust implementation of a block cipher or cipher mode, outside the module.

**Fix:** Encrypt with the module. If the crate protects nothing, waive the rule with that reason, scoped with via to the crate that uses it.

References: <https://csrc.nist.gov/projects/cryptographic-module-validation-program/faqs>

### FIPS-PRIMITIVE-CHACHA

**ChaCha20, Salsa20 and Poly1305**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `chacha20`, `chacha20poly1305`, `salsa20`, `xsalsa20poly1305`, `poly1305`, `rand_chacha`, `crypto_box` or `crypto_secretbox`.

**Why:** ChaCha20, Salsa20 and Poly1305 aren't FIPS-approved algorithms, and these crates are outside the module.

**Fix:** Use an approved algorithm, such as AES-GCM, from the module. If the crate protects nothing, waive the rule with that reason, scoped with via to the crate that uses it.

**Notes:**

- With `rand` or `rand_core`: rand's StdRng and ThreadRng run ChaCha12 (from chacha20 since rand 0.10, rand_chacha before), which isn't an approved DRBG. Keys, nonces, tokens and session IDs must come from the module (aws_lc_rs::rand or openssl::rand); if rand only makes values that protect nothing, waive with via rand.

References: <https://docs.rs/rand/latest/rand/rngs/struct.StdRng.html>

### FIPS-PRIMITIVE-HASH

**Pure-Rust hash functions**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `sha1`, `sha1_smol`, `sha2`, `sha3`, `md-5`, `md5`, `md4`, `blake2`, `blake3`, `ripemd`, `sm3`, `whirlpool`, `tiger` or `streebog`.

**Why:** A pure-Rust hash function, outside the module.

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

### FIPS-PRIMITIVE-MAC-KDF

**Pure-Rust MACs and key derivation**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `hmac`, `cmac`, `hkdf` or `pbkdf2`.

**Why:** A pure-Rust MAC or key derivation function, outside the module.

**Fix:** Use HMAC, HKDF or PBKDF2 from the module.

**Notes:**

- With `async-openai`: async-openai's webhook feature verifies webhook signatures with HMAC-SHA-256: a security use.
- With `rsa`, `ecdsa` or `rfc6979`: Deterministic ECDSA and RSA use HMAC internally; this is part of the signature crate it's beneath.

### FIPS-PRIMITIVE-PASSWORD-HASHING

**Password hashing**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `argon2`, `bcrypt`, `scrypt`, `password-hash` or `balloon-hash`.

**Why:** Argon2, bcrypt, scrypt and balloon hashing aren't FIPS-approved password-based key derivation, and these crates are outside the module.

**Fix:** Derive and verify password hashes with PBKDF2 from the module.

### FIPS-PRIMITIVE-PUBLIC-KEY

**Pure-Rust public-key cryptography**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `rsa`, `dsa`, `ecdsa`, `p224`, `p256`, `p384`, `p521`, `k256`, `sm2`, `ed25519-dalek`, `ed25519-compact`, `x25519-dalek`, `curve25519-dalek`, `ed448-goldilocks`, `x448` or `cx448`.

**Why:** A pure-Rust implementation of signatures or key agreement, outside the module.

**Fix:** Sign, verify and agree on keys with the module.

### FIPS-PRIMITIVE-POST-QUANTUM

**Pure-Rust post-quantum cryptography**: strict tier, in [`fips-aws-lc`](#fips-aws-lc) and [`fips-openssl`](#fips-openssl).

Forbids `ml-kem`, `ml-dsa`, `slh-dsa`, `pqcrypto` or `pqcrypto-*`.

**Why:** A pure-Rust (or PQClean) implementation of a post-quantum algorithm, outside the module.

**Fix:** Use ML-KEM and ML-DSA from the module where it offers them.
