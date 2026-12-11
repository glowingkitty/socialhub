# Contact discovery bucket retrieval

E2B measured server CPU time and binary body lengths using an Intel Xeon at 2.60 GHz. Each check retrieves 24 distinct buckets containing candidate contacts. The plain request adds 24 decoys and sends 48 indices. Two-server XOR PIR sends 24 selection shares to each replica. Each response bucket is padded to 160 entries of 64 bytes. The mean population is 78 entries with 10,000 opt-ins and 98 entries with 100,000 opt-ins. The fixture uses one entry per opted-in user.

| Opt-ins | Buckets | Retrieval | Server CPU per check | Upload | Download |
| ---: | ---: | --- | ---: | ---: | ---: |
| 10,000 | 128 | Prefix + decoys | 0.0133 ms | 96 B | 480 KiB |
| 10,000 | 128 | Two-server XOR PIR | 1.0741 ms | 768 B | 480 KiB |
| 100,000 | 1,024 | Prefix + decoys | 0.0147 ms | 96 B | 480 KiB |
| 100,000 | 1,024 | Two-server XOR PIR | 10.7527 ms | 6 KiB | 480 KiB |

PIR CPU and bandwidth sum the work and bytes of both replicas. CPU is process CPU averaged over two seconds of in-memory retrieval for each row. Upload and download count actual request and response buffers. The experiment excludes headers, TLS, authentication, rate limiting, database maintenance, VOPRF evaluation, connection capabilities, replica synchronization and latency. It verifies that XORing the returned shares recovers the requested bucket.

Plain retrieval has one service and inexpensive indexed reads. Large buckets, fresh decoys and disabled account-linked lookup logs reduce exposure. The server still sees every requested index during the request, and repeated checks can reveal stable query patterns through the decoys. This does not support a claim that SocialHub cannot infer queried handles.

This PIR baseline needs two independently operated, non-colluding services with matching registry snapshots. Either replica sees random-looking indices. Together they can recover the lookup. Its CPU grows with the registry because each replica scans it for every queried bucket. A single-server computational PIR scheme has a different trust model and performance profile. These figures apply only to the measured two-server design. Both variants leave a rate-limited membership test for someone who already knows a handle.

E2B shell passed 9fc98149c09e 0m45s. Reproduce in E2B with `rustc --edition 2021 -O scripts/bench/contact-discovery.rs -o /tmp/contact-discovery-bench` and `/tmp/contact-discovery-bench`.

Reference: [Chor, Goldreich, Kushilevitz and Sudan, Private Information Retrieval](https://www.cs.umd.edu/~gasarch/TOPICS/pir/first.pdf).

## Selected plain transport under HTTP load

Marco selected plain prefix retrieval. The development stack served 128 credential-free
requests per registry size from 16 concurrent workers against the Rust API and Dragonfly.
An authenticated, rate-limited issuer prefetched the one-use permits. The measurement starts
after issuance and includes permit verification, the shared counter, response copying and
sandbox loopback HTTP. Each request body is 78 bytes and requests three buckets, with one real
prefix and two random decoys. All bucket responses within one snapshot have the same size.

| Synthetic opted-in entries | Buckets | Smallest bucket before padding | Requests/s | p95 | Response body |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 | 4 | 2,442 | 353.1 | 61.3 ms | 583,686 B |
| 100,000 | 32 | 3,006 | 354.3 | 64.8 ms | 758,790 B |

These are single sandbox runs using one synthetic handle per entry and in-memory snapshots.
The responses cover about 75% and 9.4% of the respective registries per read. The run did not
exercise relay egress, WAN latency, a live registry or concurrent updates. A full real registry
needs at least 8,000 entries before four buckets of at least 2,000 real entries can exist.

The integration tests used real HTTP for blinded issuance and bucket redemption, opened the
matching account box locally, rejected credential headers and query strings, and rejected
permit replay and future-epoch stockpiling. The credentialed and credential-free paths used
separate client instances. The same E2B job checked the Rust core on the WASM target.

E2B shell passed 79317fe91613 4m28s.
