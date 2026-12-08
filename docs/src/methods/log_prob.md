# LogProb: log density and gradient

`LogProb` runs CmdStan's `method=log_prob`. It evaluates the model's log
density, up to a constant, and its gradient at given parameter values. Use it
to check a model, compare parameter values, or pass gradients to tools
outside Stan.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
write("theta.json", """{"theta": 0.3}""")
lp = stan(m, LogProb(constrained_params = "theta.json"); data)
```

## Settings

Set **exactly one** of the two parameter files. Setting neither or both
raises an `ArgumentError`.

| Field | CmdStan default | Meaning |
|---|---|---|
| `constrained_params` | — | JSON file: parameter values on their natural (constrained) scale |
| `unconstrained_params` | — | JSON file `{"params_r": [...]}`: one flat array of all unconstrained values, in declaration order |
| `jacobian` | true | Include the Jacobian of the constraining transforms |

## Output

`lp.output_files[1]` has columns `lp__`, then one gradient column per
unconstrained parameter (e.g. `g_theta`). The gradient is always taken with
respect to the **unconstrained** parameters, even when you pass constrained
values.

Use `jacobian = true` (the default) for the density that sampling targets,
and `false` for the one that `Optimize()` maximizes as an MLE.

`LogProb` does not support `num_chains`.

## Examples

```julia
# Without the Jacobian adjustment
stan(m, LogProb(constrained_params = "theta.json", jacobian = false); data)

# Unconstrained input: a flat `params_r` array, not named values.
# theta = 0.3 is logit(0.3) ≈ -0.8473 on the unconstrained scale.
write("u.json", """{"params_r": [-0.8473]}""")
stan(m, LogProb(unconstrained_params = "u.json"); data)
```

## Differences from v10

v10 has no `log_prob` support. Plan phase 4 adds passing values directly,
e.g. `LogProb(constrained_params = (theta = 0.3,))`, with the JSON written
automatically.
