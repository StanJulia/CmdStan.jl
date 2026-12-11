# Sample: MCMC sampling

`Sample` runs CmdStan's `method=sample`: NUTS by default, with static HMC or
`fixed_param` available.

```julia
using CmdStan

src = """
data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
parameters { real<lower=0,upper=1> theta; }
model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
"""
data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])

m   = StanModel("bernoulli", src)                    # compile once
fit = stan(m, Sample(); data, num_chains = 4, seed = 123)

fit.output_files      # ["…/bernoulli_sample_run1_1.csv", …, "…_run1_4.csv"]
```

## Settings

Fields left unset (`nothing`) are not passed, so CmdStan's default applies.
The names are CmdStan's own, so the
[CmdStan sample docs](https://mc-stan.org/docs/cmdstan-guide/mcmc_config.html)
apply directly.

| Field | CmdStan default | Meaning |
|---|---|---|
| `num_samples` | 1000 | Draws kept after warmup, per chain |
| `num_warmup` | 1000 | Warmup (adaptation) iterations |
| `save_warmup` | false | Also write warmup draws |
| `thin` | 1 | Keep every `thin`-th draw |
| **adapt** | | |
| `adapt_engaged` | true | Run step size / metric adaptation |
| `delta` | 0.8 | Target acceptance rate. Raise it (0.9–0.99) to reduce divergences |
| `gamma`, `kappa`, `t0` | 0.05, 0.75, 10 | Dual-averaging step-size adaptation |
| `init_buffer`, `term_buffer`, `window` | 75, 50, 25 | Warmup adaptation windows |
| `save_metric` | false | Write the adapted metric to JSON |
| **algorithm** | | |
| `algorithm` | `:hmc` | `:hmc` or `:fixed_param` (models without parameters) |
| `engine` | `:nuts` | `:nuts` or `:static` |
| `max_depth` | 10 | NUTS maximum tree depth |
| `int_time` | 2π | Static HMC integration time |
| `metric` | `:diag_e` | `:unit_e`, `:diag_e` or `:dense_e` |
| `metric_file` | none | JSON file with an initial metric |
| `stepsize` | 1 | Initial step size |
| `stepsize_jitter` | 0 | Uniform step-size jitter, between 0 and 1 |

## Run options (keywords of `stan`)

These are the same for every method:

| Keyword | Meaning |
|---|---|
| `data` | `NamedTuple`/`Dict` (written to JSON) or a path to a JSON file |
| `init` | Same forms as `data`, or a number: the radius for random uniform inits |
| `seed` | Random seed |
| `num_chains` | Chains (default 4), run in parallel |
| `chains` | `:cmdstan` (one CmdStan process, the default when the model has `STAN_THREADS`) or `:processes` (one per chain, the default otherwise) |
| `num_threads` | C++ threads per process (default `num_chains` with `:cmdstan`). More than 1 needs `STAN_THREADS`, which models have unless `cpp_options` turns it off |
| `output` | `OutputSettings(refresh=…, sig_figs=…, save_cmdstan_config=…, diagnostic_file=true)` |
| `show_logging` | Echo CmdStan's console output while running |
| `check_data`, `async`, `throw_on_error` | See [Models and runs](../model.md#Running:-stan) |

Draws are saved with full precision (`sig_figs = 18`, CmdStan's default is
8), so later runs that read them back (`GenerateQuantities`, `LogProb`)
see the same values and Stan's constraint checks pass. `OutputSettings(sig_figs =
nothing)` gives CmdStan's default and smaller files.

## Examples

```julia
# Harder posterior: smaller steps, deeper trees
stan(m, Sample(delta = 0.95, max_depth = 12); data, num_chains = 4)

# Dense metric, fewer draws, keep warmup
stan(m, Sample(metric = :dense_e, num_samples = 500, save_warmup = true); data)

# Simulation from a model without parameters
stan(m_sim, Sample(algorithm = :fixed_param, num_samples = 100); data)

# See the CmdStan command without running it
cmdline(m, Sample(delta = 0.95); num_chains = 4)
```

## Differences from StanSample.jl (v10)

| v10 | CmdStan.jl |
|---|---|
| `sm = SampleModel(name, src)` | `m = StanModel(name, src)`, the same for every method |
| `stan_sample(sm; data, num_warmups = 500)` | `stan(m, Sample(num_warmup = 500); data)` |
| `engaged = false` | `adapt_engaged = false` |
| Settings stay on the model between calls | Each call states its own settings |
| `use_cpp_chains`, `num_julia_chains`, … | `num_chains` (default 4, as in v10), with `chains = :cmdstan` or `:processes` |
| `read_samples(sm, :dataframe)` | `DataFrame(fit)` (with DataFrames loaded); see [Reading results](../results.md) |
