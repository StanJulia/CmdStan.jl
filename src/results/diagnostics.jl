# Sampler diagnostics: the checks of CmdStan's `bin/diagnose`, as values.

"""
    sampler_diagnostics(r::StanResult{Sample}; print = false, rhat_max = 1.015,
                        ess_min_ratio = 0.001, ebfmi_min = 0.3) -> NamedTuple

The checks CmdStan's `bin/diagnose` makes on sampler output, as values:

* `divergent`: divergent transitions, per chain
* `max_depth`, `treedepth_hits`: the tree depth limit and the transitions
  that reached it, per chain
* `ebfmi`: E-BFMI per chain (below `ebfmi_min` suggests HMC has trouble
  exploring the posterior)
* `high_rhat`: variables whose rank-normalized split R̂ (the larger of bulk
  and tail) exceeds `rhat_max`
* `low_ess`: variables whose effective sample size (the smaller of bulk and
  tail) is below `ess_min_ratio` per draw
* `ok`: `true` when none of these flags a problem

`print = true` also prints `bin/diagnose`'s own report.

The defaults are CmdStan 2.40's thresholds (it flags R̂ above 1.01499 and
reports this as 1.01). R̂ and ESS come from [`stan_summary`](@ref), so complex
variables are left out. Draws from `Sample(algorithm = :fixed_param)` have no
sampler columns: only R̂ and ESS are checked.

CmdStan computes one E-BFMI over all chains joined end to end; here it is
computed per chain, the usual definition, so a single bad chain shows.

This replaces v10's `diagnose(model)`. It is not the `Diagnose` method,
which checks a model's gradients.
"""
function sampler_diagnostics(r::StanResult; print::Bool = false, rhat_max::Real = 1.015,
        ess_min_ratio::Real = 0.001, ebfmi_min::Real = 0.3)
    r.method isa Sample || throw(ArgumentError(
        "sampler_diagnostics needs a Sample result, not method=$(method_name(r))"))
    require_success(r, "sampler_diagnostics")
    print && Base.print(diagnose_report(r))

    d = draws(r)
    names = column_names(r)
    col(name) = (j = findfirst(==(name), names); j === nothing ? nothing : d[:, j, :])
    nch = size(d, 3)

    div = col("divergent__")
    divergent = div === nothing ? Int[] : [count(!iszero, view(div, :, c)) for c in 1:nch]

    depth = col("treedepth__")
    max_depth = depth === nothing ? nothing :
        Int(get(stan_csvs(r)[1].config, "sample.hmc.nuts.max_depth", 10))
    treedepth_hits = depth === nothing ? Int[] :
        [count(>=(max_depth), view(depth, :, c)) for c in 1:nch]

    energy = col("energy__")
    ebfmi = energy === nothing ? Float64[] : [ebfmi_of(view(energy, :, c)) for c in 1:nch]

    s = stan_summary(r)
    ndraws = size(d, 1) * nch
    vars = [i for i in eachindex(s.name) if !endswith(s.name[i], "__")]
    high_rhat = [s.name[i] for i in vars if s.R_hat[i] > rhat_max]
    low_ess = [s.name[i] for i in vars if min(s.ESS_bulk[i], s.ESS_tail[i]) / ndraws < ess_min_ratio]

    ok = all(iszero, divergent) && all(iszero, treedepth_hits) &&
         all(>=(ebfmi_min), ebfmi) && isempty(high_rhat) && isempty(low_ess)
    (; ok, num_draws = ndraws, divergent, max_depth, treedepth_hits, ebfmi,
       high_rhat, low_ess)
end

# Energy Bayesian fraction of missing information of one chain.
function ebfmi_of(e::AbstractVector)
    m = sum(e) / length(e)
    sum(abs2, diff(e)) / sum(x -> abs2(x - m), e)
end

# `bin/diagnose`'s text report.
function diagnose_report(r::StanResult)
    exe = joinpath(r.model.cmdstan_home, "bin", Sys.iswindows() ? "diagnose.exe" : "diagnose")
    out = IOBuffer()
    run(pipeline(ignorestatus(`$exe $(summary_inputs(r.output_files, run_base(r)))`); stdout = out, stderr = out))
    String(take!(out))
end
