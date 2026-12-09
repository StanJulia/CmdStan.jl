# Method chaining: results and Julia values as inputs to other methods.
#
#   Laplace(mode = opt)                         Optimize result → mode
#   GenerateQuantities(fitted_params = fit)     draws → one chain per file
#   stan(m, Sample(); init = pathfinder_fit)    draws → per-chain inits
#   LogProb(constrained_params = (theta = .3,)) Julia values → JSON

has_draws(r::StanResult) = r.method isa Union{Sample,Pathfinder,Laplace,Variational}

function require_success(r::StanResult, what)
    success(r) || throw(ArgumentError("$what: the $(method_name(r)) result did not succeed"))
end

"Names of the program's `parameters` block, from `stanc --info`."
parameter_names(model::StanModel) = collect(String, keys(model_info(model)["parameters"]))

"""
    parameter_values(r::StanResult, model, k) -> Dict

Values of `model`'s parameters at draw `k` of `r` (all chains stacked), or at
the optimum for an `Optimize` result. Shaped as declared, ready for JSON.
"""
function parameter_values(r::StanResult, model::StanModel, k::Int = 0)
    vars = stan_variables(r)
    d = Dict{String,Any}()
    for name in parameter_names(model)
        haskey(vars, Symbol(name)) || throw(ArgumentError(
            "parameter `$name` of model `$(model.name)` is not in the $(method_name(r)) result"))
        x = vars[Symbol(name)]
        d[name] = r.method isa Optimize ? x :
            (ndims(x) == 1 ? x[k] : copy(selectdim(x, 1, k)))
    end
    d
end

# --- Laplace(mode = …) ---------------------------------------------------------------

function prepare_method(l::Laplace, model::StanModel, base)
    mode, jacobian = l.mode, l.jacobian
    if mode isa StanResult
        mode.method isa Optimize || throw(ArgumentError(
            "Laplace mode must be an Optimize result, not $(method_name(mode))"))
        require_success(mode, "Laplace mode")
        # Use the same Jacobian setting as the optimization unless told otherwise.
        jacobian === nothing && (jacobian = mode.method.jacobian === true)
        mode = mode.method.save_iterations === true ?
            write_input(parameter_values(mode, model), base * "_mode.json") :
            mode.output_files[1]
    elseif mode isa Union{AbstractDict,NamedTuple}
        mode = write_input(mode, base * "_mode.json")
    end
    Laplace(; mode, jacobian, draws = l.draws, calculate_lp = l.calculate_lp)
end

# --- GenerateQuantities(fitted_params = …) -------------------------------------------

fitted_files(x::AbstractString) = String.(strip.(split(x, ',')))
fitted_files(x::AbstractVector{<:AbstractString}) = String.(x)
function fitted_files(r::StanResult)
    has_draws(r) || throw(ArgumentError(
        "fitted_params needs a result with draws, not $(method_name(r))"))
    require_success(r, "GenerateQuantities fitted_params")
    r.output_files
end
fitted_files(x) = throw(ArgumentError(
    "fitted_params must be a result, a CSV path or a Vector of paths, not $(typeof(x))"))

function prepare_method(g::GenerateQuantities, model::StanModel, base)
    files = fitted_files(g.fitted_params)
    for f in files
        isfile(f) || throw(ArgumentError("fitted_params file not found: $f"))
    end
    GenerateQuantities(fitted_params = join(files, ","))
end

implied_chains(g::GenerateQuantities) = length(fitted_files(g.fitted_params))

# --- LogProb(constrained_params / unconstrained_params = …) --------------------------

function prepare_method(l::LogProb, model::StanModel, base)
    c, u = l.constrained_params, l.unconstrained_params
    if c isa StanResult
        has_draws(c) || c.method isa Optimize || throw(ArgumentError(
            "constrained_params needs a result with draws, not $(method_name(c))"))
        require_success(c, "LogProb constrained_params")
        c = write_param_draws(c, model, base * "_constrained_params.csv")
    elseif c isa Union{AbstractDict,NamedTuple}
        c = write_input(c, base * "_constrained_params.json")
    end
    if u isa AbstractVector{<:Real}
        u = write_input(Dict("params_r" => u), base * "_unconstrained_params.json")
    end
    LogProb(; constrained_params = c, unconstrained_params = u, jacobian = l.jacobian)
end

"""
Write the `parameters` columns of `r`'s draws (all chains, chain 1 first; no
warmup, no Variational mean row) to a plain CSV for `log_prob`, which would
otherwise read every row of the output files, warmup and mean row included.
"""
function write_param_draws(r::StanResult, model::StanModel, file)
    pset = Set(parameter_names(model))
    names = column_names(r)
    cols = findall(c -> base_name(c) in pset, names)
    isempty(cols) && throw(ArgumentError(
        "constrained_params: the $(method_name(r)) result has no parameters of model `$(model.name)`"))
    d = draws(r)
    open(file, "w") do io
        println(io, join(names[cols], ','))
        for ch in axes(d, 3), i in axes(d, 1)
            println(io, join((repr(d[i, j, ch]) for j in cols), ','))
        end
    end
    file
end

# --- init = result ------------------------------------------------------------------

function write_inits(r::StanResult, base, n; model::StanModel, seed = nothing, kw...)
    require_success(r, "init")
    if r.method isa Optimize
        vals = fill(parameter_values(r, model), n)
    else
        has_draws(r) || throw(ArgumentError(
            "init needs a result with draws or an Optimize result, not $(method_name(r))"))
        ndraw = size(stacked_data(r), 1)
        rng = seed === nothing ? Random.default_rng() : Random.Xoshiro(seed)
        picks = ndraw >= n ? Random.randperm(rng, ndraw)[1:n] : rand(rng, 1:ndraw, n)
        vals = [parameter_values(r, model, k) for k in picks]
    end
    write_inits(vals, base, n)
end
