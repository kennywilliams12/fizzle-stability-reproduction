# Small-Scale Reproduction of Fizzle's Stability Claim

This repository contains a **small, focused reproduction** of one claim of the paper:

> N. Bennett, T. Tucker, C. Stillman, W. Enck, P. Traynor, and K. Butler.
> **Fizzle: A Framework for Deterministic and Reproducible Network Fuzzing.**
> 2026 IEEE Symposium on Security and Privacy (SP), pp. 2868–2884.
> DOI: [10.1109/SP63933.2026.00091](https://doi.org/10.1109/SP63933.2026.00091)

It was written as part of the seminar *Hot Topics in Applied Security* (Université de Neuchâtel) to complement my report on the paper.

## Relation to the original project

This is **not** a fork or a new version of Fizzle. All fuzzing code comes from the authors' official repositories:

| Repository | Content |
|---|---|
| [determsim/fizzle](https://github.com/determsim/fizzle) | The Fizzle library itself |
| [determsim/fizzle-artifact](https://github.com/determsim/fizzle-artifact) | The authors' research artifact: Fizzle, AFLNet and Nyx-Net executors ported to LibAFL, Docker files and scripts that reproduce the paper's claims |

The artifact is included here as a **git submodule** (`fizzle-artifact/`), pinned to a fixed commit, so its code is referenced, not copied. This repository only adds:

- `run_experiment.sh`: runs a reduced version of the stability experiment;
- `apply_fixes.sh`: build fixes needed to compile the artifact today (see below);
- `analyse_stability.py`: extracts stability and speed from the results;
- `results/`: the results I obtained.

## Which claim is tested

The paper claims that Fizzle reaches **100% stability** on ProFuzzBench servers, while AFLNet and Nyx-Net do not (paper, Figure 3). Stability is the share of coverage that stays the same when the same input is run again.

The authors' artifact checks this claim with `aec_claim1.sh` (four servers, 2 hours each). This repository runs a **reduced version**:

| | Paper | This reproduction |
|---|---|---|
| Servers | 12 ProFuzzBench servers | 1 server (LightFTP by default) |
| Duration | 10 × 24 hours | 1 hour per executor (configurable) |
| Executors | Fizzle, AFLNet, Nyx-Net (re-implemented in LibAFL) | Fizzle and AFLNet (Nyx-Net optional) |
| Machine | 64-core server | [your machine] |

As in the paper, AFLNet and Nyx-Net are **the authors' re-implementations of their executors inside LibAFL**, not the complete original tools.

## Requirements

- Linux x86-64 (Ubuntu 24.04 recommended), at least 2 cores
- Docker, root access, and plenty of free disk space
- Not suitable for Google Colab or Docker Desktop: the artifact needs Docker and changes kernel settings (ASLR, core pattern)

## How to run

```bash
# 1. Clone this repository with the artifact submodule
git clone --recurse-submodules https://github.com/kennywilliams12/fizzle-stability-reproduction
cd fizzle-stability-reproduction

# 2. Prepare the machine (disables ASLR, sets core pattern and CPU governor)
sudo ./fizzle-artifact/prepare_environ.sh

# 3. Run the experiment (Fizzle then AFLNet, 1 hour each, on CPU core 0)
./run_experiment.sh
#    options, for example:
#    TARGET=lightftp DURATION=3600 EXECUTORS="fizzle aflnet preload" ./run_experiment.sh

# 4. Restore the machine settings
sudo ./fizzle-artifact/cleanup_environ.sh
```

Campaigns run **one after the other on the same core**, so that the executors do not compete for the CPU.

Each run creates a folder `results/<date>-<target>/` with:
- `setup.txt`: settings, machine and artifact commit;
- `<executor>/<target>/`: the raw fuzzing output (queue, etc.);
- `<executor>/log.txt`: the container log;
- `summary.txt`: stability and speed for each executor.

To analyse existing results again:

```bash
python3 analyse_stability.py results/<folder>/fizzle/lightftp results/<folder>/aflnet/lightftp
```

## Build fix needed in December 2026

The artifact does not build as-is any more. It compiles Fizzle with the *latest* Rust nightly (`rust-toolchain.toml`: `channel = "nightly"`). Newer nightlies renamed the unstable method `Layout::dangling` to `Layout::dangling_ptr`, so the dependency `embedded-alloc 0.6.0` fails to compile (error `E0599`).

`apply_fixes.sh` (run automatically by `run_experiment.sh`) changes only the build setup, not the fuzzing code:

1. pins the Rust nightly used for Fizzle to `nightly-2025-10-15`, the date of the artifact commit;
2. tells Cargo to prefer dependency versions compatible with that compiler;
3. installs this toolchain in the base Docker image.

This is itself a small reproducibility finding: an artifact that depends on a moving toolchain can stop building a few months after its evaluation.

## How stability is computed

The artifact names each queue entry like
`id:000123,src:000045,time:812,execs:401234,unstable:0,reached:1534,edges:65536,...`
where `reached` is the number of coverage edges reached so far and `unstable` the number of edges marked unstable during calibration.
`analyse_stability.py` reports, at the last queue entry:

- **stability** = 1 − unstable / reached
- **executions per second** = execs / time

## Results

One-hour campaigns on LightFTP, 11 December 2026, one CPU core each, Windows laptop with Ubuntu under WSL2
(raw data: `results/20261211-194728-lightftp/`).

| Executor | Edges reached | Unstable edges | Stability | Exec/s |
|---|---|---|---|---|
| Fizzle | 299 | 0 | **100.0 %** | **238.5** |
| AFLNet (LibAFL) | 253 | 20 | 92.1 % | 14.6 |
| Nyx-Net preload (LibAFL) | – | – | could not start | – |

Observations:

- **Fizzle stays at 100 % stability for the whole hour**, which confirms the paper's claim on this server.
- **AFLNet's instability grows with time**: its first unstable edges appear only after about 25 minutes (9 unstable edges after 5 minutes in a test run, 20 after one hour). Short campaigns therefore underestimate instability.
- **Fizzle is about 16 times faster** than the AFLNet executor, consistent with Figure 8 of the paper.
- **The LibAFL AFLNet executor is much more stable than the original AFLNet in Figure 3 of the paper** (about 27 % on LightFTP). Figure 3 measures the complete original tools, while the rest of the paper compares re-implemented executors.
- **The Nyx-Net executor could not be started.** The forkserver fails with `Could not read from st pipe. Expected 4 bytes, got 0 bytes`. The preloaded library (`preload_fuzzer/src/ld_preload_fuzz.c`) only activates for a program whose `argv[0]` is `./target_executable`; otherwise it lets the program run but still calls `system()` from its `getenv` hook, which starts a chain of `sh` processes and ends in a segmentation fault. Running the server as `./target_executable` did not fix the forkserver error.
- Edge counts are **not** compared between executors: as the paper explains (Section 5.3), the executors do not record coverage at the same moments.

## Limitations

- One server and short campaigns: this checks the **stability** claim only, not the coverage results, which need 24-hour runs.
- Executions per second depend on the machine and cannot be compared directly with the paper's absolute values; the ratio between executors is more meaningful.

## References

- Fizzle paper: see above.
- [1] V.-T. Pham, M. Böhme, A. Roychoudhury. AFLNet: A Greybox Fuzzer for Network Protocols. ICST 2020.
- [2] S. Schumilo et al. Nyx-Net: Network Fuzzing with Incremental Snapshots. EuroSys 2022.
- [3] A. Fioraldi et al. LibAFL: A Framework to Build Modular and Reusable Fuzzers. CCS 2022.
- [4] R. Natella, V.-T. Pham. ProFuzzBench: A Benchmark for Stateful Protocol Fuzzing. ISSTA 2021.

## License

The scripts in this repository are released under the MIT License (see `LICENSE`).
The submodule `fizzle-artifact/` keeps its own license (BSD 3-Clause, © Team Fizzle).
