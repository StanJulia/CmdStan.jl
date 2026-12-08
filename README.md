# CmdstanJ

Working name for **Stan.jl v11**: one package that runs every CmdStan method
(`sample`, `optimize`, `variational`, `pathfinder`, `laplace`,
`generate_quantities`, `log_prob`, `diagnose`) on one compiled model.

```julia
using CmdstanJ

src = """
data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
parameters { real<lower=0,upper=1> theta; }
model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
"""
data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])

m   = StanModel("bernoulli", src)                       # compile once
fit = stan(m, Sample(num_samples = 500); data, num_chains = 4)
opt = stan(m, Optimize(jacobian = true); data)
lap = stan(m, Laplace(mode = opt.output_files[1], draws = 1000); data)
pf  = stan(m, Pathfinder(num_paths = 4); data)

cmdline(m, Sample(delta = 0.95))   # inspect the command without running it
```

Requires CmdStan, found from `ENV["CMDSTAN"]`/`ENV["JULIA_CMDSTAN_HOME"]` or set
with `set_cmdstan_home!`.

Status: **phase 0 skeleton**. Runs all methods and returns file paths, but
does not yet read results into Julia tables. See [docs/src/plan.md](docs/src/plan.md); method help is in [docs/src/methods](docs/src/methods).
