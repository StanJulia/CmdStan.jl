"""
    Optimize(; kwargs...)

CmdStan `method=optimize`: posterior mode (`jacobian = true`, MAP) or MLE.
Use it with [`stan`](@ref):

    opt = stan(model, Optimize(jacobian = true); data)

Unset fields are not passed, so CmdStan's default (shown) applies.

* `algorithm` (`:lbfgs`, or `:bfgs`, `:newton`), `jacobian` (false),
  `iter` (2000), `save_iterations` (false)
* (L-)BFGS: `init_alpha` (0.001), `tol_obj` (1e-12), `tol_rel_obj` (1e4),
  `tol_grad` (1e-8), `tol_rel_grad` (1e7), `tol_param` (1e-8)
* L-BFGS only: `history_size` (5)

Output: one row (`lp__` + all variables) at the optimum.
See `docs/src/methods/optimize.md`.
"""
Base.@kwdef struct Optimize <: StanMethod
    algorithm::Union{Nothing,Symbol} = nothing     # :lbfgs | :bfgs | :newton
    init_alpha::Union{Nothing,Float64} = nothing
    tol_obj::Union{Nothing,Float64} = nothing
    tol_rel_obj::Union{Nothing,Float64} = nothing
    tol_grad::Union{Nothing,Float64} = nothing
    tol_rel_grad::Union{Nothing,Float64} = nothing
    tol_param::Union{Nothing,Float64} = nothing
    history_size::Union{Nothing,Int} = nothing     # lbfgs only
    jacobian::Union{Nothing,Bool} = nothing
    iter::Union{Nothing,Int} = nothing
    save_iterations::Union{Nothing,Bool} = nothing
end

method_name(::Type{Optimize}) = "optimize"

const _BFGS_TOLS = (:init_alpha, :tol_obj, :tol_rel_obj, :tol_grad, :tol_rel_grad, :tol_param)

function method_args(o::Optimize)
    args = String[]
    alg = o.algorithm
    tols = kvs(o, _BFGS_TOLS...)
    lbfgs_only = kv(:history_size, o.history_size)
    if alg === :newton
        isempty(tols) && isempty(lbfgs_only) ||
            throw(ArgumentError("BFGS tolerances/history_size do not apply to algorithm=:newton"))
        push!(args, "algorithm=newton")
    elseif alg === :bfgs
        isempty(lbfgs_only) || throw(ArgumentError("history_size only applies to :lbfgs"))
        append!(args, ["algorithm=bfgs"; tols])
    elseif alg === :lbfgs || !isempty(tols) || !isempty(lbfgs_only)
        append!(args, ["algorithm=lbfgs"; tols; lbfgs_only])
    end
    append!(args, kvs(o, :jacobian, :iter, :save_iterations))
    args
end
