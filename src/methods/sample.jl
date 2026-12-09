"""
    Sample(; kwargs...)

CmdStan `method=sample`: MCMC with NUTS (default), static HMC or `fixed_param`.
Use it with [`stan`](@ref):

    fit = stan(model, Sample(num_samples = 500, delta = 0.95); data, num_chains = 4)

Unset fields are not passed, so CmdStan's default (shown) applies.

* `num_samples` (1000), `num_warmup` (1000), `save_warmup` (false), `thin` (1)
* adapt: `adapt_engaged` (true), `delta` (0.8), `gamma` (0.05), `kappa` (0.75),
  `t0` (10), `init_buffer` (75), `term_buffer` (50), `window` (25),
  `save_metric` (false)
* `algorithm` (`:hmc`) or `:fixed_param`; `engine` (`:nuts`) or `:static`
* `max_depth` (10, nuts), `int_time` (2π, static)
* `metric` (`:diag_e`, or `:unit_e`, `:dense_e`), `metric_file`,
  `stepsize` (1), `stepsize_jitter` (0)

Data, inits, seed, chains and output settings are keywords of `stan`.
See `docs/src/methods/sample.md` for details and differences from v10.
"""
Base.@kwdef struct Sample <: StanMethod
    num_samples::Union{Nothing,Int} = nothing
    num_warmup::Union{Nothing,Int} = nothing
    save_warmup::Union{Nothing,Bool} = nothing
    thin::Union{Nothing,Int} = nothing
    # adapt
    adapt_engaged::Union{Nothing,Bool} = nothing
    gamma::Union{Nothing,Float64} = nothing
    delta::Union{Nothing,Float64} = nothing
    kappa::Union{Nothing,Float64} = nothing
    t0::Union{Nothing,Float64} = nothing
    init_buffer::Union{Nothing,Int} = nothing
    term_buffer::Union{Nothing,Int} = nothing
    window::Union{Nothing,Int} = nothing
    save_metric::Union{Nothing,Bool} = nothing
    # algorithm
    algorithm::Union{Nothing,Symbol} = nothing     # :hmc | :fixed_param
    engine::Union{Nothing,Symbol} = nothing        # :nuts | :static
    max_depth::Union{Nothing,Int} = nothing        # nuts
    int_time::Union{Nothing,Float64} = nothing     # static
    metric::Union{Nothing,Symbol} = nothing        # :unit_e | :diag_e | :dense_e
    metric_file::Union{Nothing,String} = nothing
    stepsize::Union{Nothing,Float64} = nothing
    stepsize_jitter::Union{Nothing,Float64} = nothing
end

method_name(::Type{Sample}) = "sample"
supports_chains(::Sample) = true

function method_args(s::Sample)
    args = kvs(s, :num_samples, :num_warmup, :save_warmup, :thin)
    adapt = [kv(:engaged, s.adapt_engaged);
             kvs(s, :gamma, :delta, :kappa, :t0, :init_buffer, :term_buffer,
                 :window, :save_metric)]
    append!(args, group("adapt", adapt))

    alg = s.algorithm
    engine = sample_engine(s)
    # Order matters to CmdStan's parser: engine-specific args directly follow
    # `engine=…`, then the hmc-level args.
    hmc_args = [kv(:engine, engine);
                engine === :static ? kv(:int_time, s.int_time) : kv(:max_depth, s.max_depth);
                kvs(s, :metric, :metric_file, :stepsize, :stepsize_jitter)]
    if alg === :fixed_param
        isempty(hmc_args) ||
            throw(ArgumentError("HMC settings do not apply to algorithm=:fixed_param"))
        push!(args, "algorithm=fixed_param")
    elseif alg === :hmc || !isempty(hmc_args)
        append!(args, ["algorithm=hmc"; hmc_args])
    end
    args
end

# `max_depth` implies NUTS and `int_time` implies static HMC; CmdStan requires
# the `engine=` token before either.
function sample_engine(s::Sample)
    e = s.engine
    if s.max_depth !== nothing && s.int_time !== nothing
        throw(ArgumentError("max_depth (NUTS) and int_time (static HMC) are mutually exclusive"))
    elseif s.max_depth !== nothing
        e in (nothing, :nuts) || throw(ArgumentError("max_depth requires engine=:nuts"))
        return :nuts
    elseif s.int_time !== nothing
        e in (nothing, :static) || throw(ArgumentError("int_time requires engine=:static"))
        return :static
    end
    e
end
