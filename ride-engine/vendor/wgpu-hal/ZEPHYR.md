# Vendored wgpu-hal 31.0.1

Copied unchanged from crates.io (MIT OR Apache-2.0, see its LICENSE files) except `src/metal/adapter.rs`: `is_virtual` is also true when building for the iOS simulator (`target_abi = "sim"`). The simulator's GPU aborts the process on the render indirect-command-buffer probe instead of failing it, as Apple's paravirtual device does, but its name doesn't contain "virtual", so wgpu ran the probe and the engine never started in the simulator.

Drop this copy and the `[patch.crates-io]` entry in `ride-engine/Cargo.toml` once upstream wgpu skips the probe in the simulator, and when bumping wgpu, re-copy the new version and reapply the one line.
