"""
    LogProb(; constrained_params | unconstrained_params, jacobian = nothing)

CmdStan `method=log_prob`: log density (up to a constant) and gradient at the
given parameter values. Set exactly one of:

* `constrained_params`: a `NamedTuple`/`Dict` of values (`(theta = 0.3,)`),
  a result with draws (one lp/gradient row per draw, all chains, chain 1
  first; saved warmup and Variational's mean row are left out, as in
  `draws(result)`), or a path to a JSON file or Stan CSV (CmdStan reads
  every row of a CSV, warmup included)
* `unconstrained_params`: a `Vector` of unconstrained values, or a JSON file
  holding `{"params_r": [...]}`

    lp = stan(model, LogProb(constrained_params = (theta = 0.3,)); data)

* `jacobian` (true)

Output: `lp__`, `g_…` (gradient with respect to the unconstrained parameters).
See `docs/src/methods/log_prob.md`.
"""
Base.@kwdef struct LogProb <: StanMethod
    unconstrained_params::Any = nothing
    constrained_params::Any = nothing
    jacobian::Union{Nothing,Bool} = nothing
end

method_name(::Type{LogProb}) = "log_prob"

function method_args(l::LogProb)
    (l.unconstrained_params === nothing) ⊻ (l.constrained_params === nothing) ||
        throw(ArgumentError("LogProb: set exactly one of unconstrained_params / constrained_params"))
    [kv(:unconstrained_params, input_path(l.unconstrained_params, "unconstrained_params"));
     kv(:constrained_params, input_path(l.constrained_params, "constrained_params"));
     kv(:jacobian, l.jacobian)]
end

