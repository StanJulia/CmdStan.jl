"""
    Variational(; kwargs...)

CmdStan `method=variational`: ADVI with `:meanfield` (default) or `:fullrank`.

    vi = stan(model, Variational(algorithm = :fullrank); data, seed = 1)

* `iter` (10000), `grad_samples` (1), `elbo_samples` (100), `eta` (1)
* `adapt_engaged` (true), `adapt_iter` (50)
* `tol_rel_obj` (0.01), `eval_elbo` (100), `output_samples` (1000)

Output: `lp__`, `log_p__`, `log_g__` + all variables. The first row is the
mean of the approximation, the rest are draws.
See `docs/src/methods/variational.md`.
"""
Base.@kwdef struct Variational <: StanMethod
    algorithm::Union{Nothing,Symbol} = nothing     # :meanfield | :fullrank
    iter::Union{Nothing,Int} = nothing
    grad_samples::Union{Nothing,Int} = nothing
    elbo_samples::Union{Nothing,Int} = nothing
    eta::Union{Nothing,Float64} = nothing
    adapt_engaged::Union{Nothing,Bool} = nothing
    adapt_iter::Union{Nothing,Int} = nothing
    tol_rel_obj::Union{Nothing,Float64} = nothing
    eval_elbo::Union{Nothing,Int} = nothing
    output_samples::Union{Nothing,Int} = nothing
end

method_name(::Type{Variational}) = "variational"

function method_args(v::Variational)
    args = kv(:algorithm, v.algorithm)
    append!(args, kvs(v, :iter, :grad_samples, :elbo_samples, :eta))
    append!(args, group("adapt", [kv(:engaged, v.adapt_engaged); kv(:iter, v.adapt_iter)]))
    append!(args, kvs(v, :tol_rel_obj, :eval_elbo, :output_samples))
    args
end
