module InferenceObjectsExt

using CmdStanJ
using CmdStanJ: StanResult, Sample, GenerateQuantities, stan_metadata
import InferenceObjects
using InferenceObjects: InferenceData, from_namedtuple

# ArviZ names for CmdStan's sampler columns.
const SAMPLE_STATS = (
    lp__ = :lp, accept_stat__ = :acceptance_rate, stepsize__ = :step_size,
    treedepth__ = :tree_depth, n_leapfrog__ = :n_steps, divergent__ = :diverging,
    energy__ = :energy)

as_tuple(::Nothing) = ()
as_tuple(s::Symbol) = (s,)
as_tuple(s) = Tuple(Symbol.(s))

function groups(nt::NamedTuple, log_likelihood_var, posterior_predictive_var, predictions_var)
    taken = Dict{Symbol,Symbol}()
    for (g, vars) in ((:log_likelihood, log_likelihood_var),
                      (:posterior_predictive, posterior_predictive_var),
                      (:predictions, predictions_var))
        for v in as_tuple(vars)
            haskey(nt, v) || throw(ArgumentError("no variable `$v` for the $g group"))
            taken[v] = g
        end
    end
    pick(f) = (k = Tuple(filter(f, keys(nt))); NamedTuple{k}(map(x -> nt[x], k)))
    stats = pick(k -> haskey(SAMPLE_STATS, k))
    stats = NamedTuple{Tuple(SAMPLE_STATS[k] for k in keys(stats))}(values(stats))
    others = pick(k -> endswith(string(k), "__") && !haskey(SAMPLE_STATS, k))
    stats = merge(stats, others)
    posterior = pick(k -> !endswith(string(k), "__") && !haskey(taken, k))
    extra = NamedTuple(g => pick(k -> get(taken, k, nothing) === g)
                       for g in (:log_likelihood, :posterior_predictive, :predictions))
    extra = NamedTuple(g => v for (g, v) in pairs(extra) if !isempty(v))
    posterior, merge((; sample_stats = stats), extra)
end

# InferenceData holds real arrays only: tuples are left out, and complex
# variables become `<name>_real` and `<name>_imag` (InferenceObjects 0.4
# overflows the stack on complex arrays).
function real_arrays(nt::NamedTuple; warn = true)
    out = Pair{Symbol,Any}[]
    dropped = Symbol[]
    for (k, x) in pairs(nt)
        T = eltype(x)
        if T <: Tuple || T === Tuple
            push!(dropped, k)
        elseif T <: Complex
            push!(out, Symbol(k, "_real") => real.(x), Symbol(k, "_imag") => imag.(x))
        else
            push!(out, k => x)
        end
    end
    (warn && !isempty(dropped)) && @warn "InferenceData cannot hold tuples; left out: $(join(dropped, ", "))"
    (; out...)
end

function build(r, part, llv, ppv, pv; kwargs...)
    nt = real_arrays(CmdStanJ.all_variables(r; warmup = part, by_chain = true);
                     warn = part !== :only)
    posterior, gs = groups(nt, llv, ppv, pv)
    from_namedtuple(posterior; gs..., kwargs...)
end

function CmdStanJ.inferencedata(r::StanResult;
        include_warmup::Bool = true,
        log_likelihood_var = nothing,
        posterior_predictive_var = nothing,
        predictions_var = nothing,
        kwargs...)
    r.method isa Union{Sample,GenerateQuantities} || throw(ArgumentError(
        "inferencedata needs Sample or GenerateQuantities draws, not method=$(method_name(r))"))
    known = Set(Symbol(v.name) for v in stan_metadata(r).variables)
    for (g, vars) in ((:log_likelihood, log_likelihood_var),
                      (:posterior_predictive, posterior_predictive_var),
                      (:predictions, predictions_var)), v in as_tuple(vars)
        v in known || throw(ArgumentError("no variable `$v` for the $g group"))
    end
    idata = build(r, false, log_likelihood_var, posterior_predictive_var, predictions_var; kwargs...)
    if include_warmup && any(>(0), stan_metadata(r).num_warmup_draws)
        w = build(r, :only, log_likelihood_var, posterior_predictive_var, predictions_var; kwargs...)
        renamed = InferenceData(NamedTuple(Symbol("warmup_", k) => w[k] for k in keys(w)))
        idata = merge(idata, renamed)
    end
    idata
end

end
