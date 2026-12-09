# SSH key fixtures

Test-only keys, generated with `ssh-keygen` on 2026-10-20 and used for nothing else. They exist
so the host key loader is checked against files OpenSSH itself wrote, rather than against bytes
the tests assembled from the loader's own reading of the format.

| File | Made with |
|---|---|
| `host_ed25519`, `host_ed25519.pub` | `ssh-keygen -t ed25519 -N ""` |
| `host_ed25519_encrypted` | `ssh-keygen -t ed25519 -N "fixture-passphrase"` |
| `host_ecdsa` | `ssh-keygen -t ecdsa -b 256 -N ""` |
| `host_ecdsa_p384`, `host_ecdsa_p384_scalar48`, `host_ecdsa_p384_scalar47` | `ssh-keygen -t ecdsa -b 384 -N "" -C test-key` (2026-12-08, OpenSSH 10.5p1). Three of 1,500 keys generated that day, chosen for how each encodes its private scalar, an SSH mpint: 49 bytes (top bit set, so a zero byte leads; 734 of the 1,500), 48 bytes (764), and 47 bytes (top byte zero and left out; 2) |
| `host_ecdsa_p384.pub`, `host_ecdsa_p384_scalar48.pub`, `host_ecdsa_p384_scalar47.pub` | `ssh-keygen -y -f <key>`: the public half OpenSSH derives from each private key, which the loader's result is compared with |
| `host_ecdsa_p384_encrypted` | `ssh-keygen -t ecdsa -b 384 -N "fixture-passphrase" -C test-key` |
| `host_ecdsa_p521` | `ssh-keygen -t ecdsa -b 521 -N "" -C test-key` |
| `user_ed25519`, `user_ed25519.pub` | `ssh-keygen -t ed25519 -N "" -C fixture-user` (2026-10-24, OpenSSH 10.3p1) |
| `user_ca_ed25519.pub` | `ssh-keygen -t ed25519 -N "" -C fixture-ca`; the private half was deleted after signing |
| `user_ed25519-cert.pub` | `ssh-keygen -s user_ca_ed25519 -I fixture-key-id -n alice,ops -V 20260101000000Z:20360101000000Z -z 42 user_ed25519.pub` |
| `user_ed25519-cert.txt` | `TZ=UTC ssh-keygen -L -f user_ed25519-cert.pub`: the expected values for the certificate tests |

Every key here is a throwaway: none has been, or should be, a real host's or user's key. The
negative P-384 tests alter these files one field at a time in memory (`ECDSAKeyFile` in
`HostKeyTestSupport.swift`); no altered file is checked in.

Git does not keep a file's mode, so the tests copy each fixture to a temporary file with mode
`0600` before loading it.
