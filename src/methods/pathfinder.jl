"""
    Pathfinder(; kwargs...)

CmdStan `method=pathfinder`: fast variational approximation along L-BFGS paths,
combined by PSIS resampling. Good for quick looks and sampler inits.

    pf = stan(model, Pathfinder(num_paths = 4); data, seed = 1)

* `num_paths` (4), `num_draws` (1000), `num_psis_draws` (1000),
  `psis_resample` (true), `calculate_lp` (true), `save_single_paths` (false)
* `num_elbo_draws` (25), `max_lbfgs_iters` (1000), `history_size` (5)
* `init_alpha`, `tol_obj`, `tol_rel_obj`, `tol_grad`, `tol_rel_grad`,
  `tol_param`: as [`Optimize`](@ref)

Output: `lp_approx__`, `lp__`, `path__` + all variables, one row per draw.
See `docs/src/methods/pathfinder.md`.
"""
Base.@kwdef struct Pathfinder <: StanMethod
    init_alpha::Union{Nothing,Float64} = nothing
    tol_obj::Union{Nothing,Float64} = nothing
    tol_rel_obj::Union{Nothing,Float64} = nothing
    tol_grad::Union{Nothing,Float64} = nothing
    tol_rel_grad::Union{Nothing,Float64} = nothing
    tol_param::Union{Nothing,Float64} = nothing
    history_size::Union{Nothing,Int} = nothing
    num_psis_draws::Union{Nothing,Int} = nothing
    num_paths::Union{Nothing,Int} = nothing
    save_single_paths::Union{Nothing,Bool} = nothing
    psis_resample::Union{Nothing,Bool} = nothing
    calculate_lp::Union{Nothing,Bool} = nothing
    max_lbfgs_iters::Union{Nothing,Int} = nothing
    num_draws::Union{Nothing,Int} = nothing
    num_elbo_draws::Union{Nothing,Int} = nothing
end

method_name(::Pathfinder) = "pathfinder"

method_args(p::Pathfinder) = kvs(p, fieldnames(Pathfinder)...)

min_cmdstan_version(::Pathfinder) = v"2.33.0"
