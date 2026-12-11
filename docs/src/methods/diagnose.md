# Diagnose: gradient check

`Diagnose` runs CmdStan's `method=diagnose test=gradient`. It compares the
model's gradient, from automatic differentiation, with a finite-difference
estimate at one point. A mismatch usually means a model bug, such as a
discontinuity or a non-differentiable function.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
d = stan(m, Diagnose(); data, seed = 1)
```

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `epsilon` | 1e-6 | Finite-difference step size |
| `error` | 1e-6 | Threshold above which a difference is reported as an error |

The check runs at the inits (random unless `init` is given), on the
unconstrained scale.

## Output

The result is written as **comment lines** (`#`) in `d.output_files[1]`,
one line per unconstrained parameter:

```
#  param idx           value           model     finite diff           error
#          0         1.78347         -7.2735         -7.2735       4.378e-09
```

`value` is the unconstrained parameter value. `model` and `finite diff` are
the two gradients. `table(d)` returns them parsed (`param_idx`, `value`,
`model`, `finite_diff`, `error`).

`Diagnose` does not support `num_chains`.

## Examples

```julia
# Check at a specific point, with a larger step
stan(m, Diagnose(epsilon = 1e-4, error = 1e-5); data, init = (theta = 0.5,))
```

## Differences from StanDiagnose.jl (v10)

| v10 | CmdStan.jl |
|---|---|
| `dm = DiagnoseModel(name, src)` | `m = StanModel(name, src)`, the same for every method |
| `stan_diagnose(dm; data)` | `stan(m, Diagnose(); data)` |
| `read_diagnose(dm)` | `table(d)` or `read_diagnose(d.output_files[1])` |
