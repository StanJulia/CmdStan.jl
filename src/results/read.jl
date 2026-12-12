# Reading a StanResult's files into Julia values.
#
#   draws(r)               draws × columns × chains Array{Float64,3}
#   column_names(r)        the CSV column names
#   stan_variable(r, :x)   one variable, shaped: (draws, dims...) with the
#                          chains stacked; just (dims...) for Optimize
#   stan_variables(r)      all program variables as a NamedTuple
#   method_variables(r)    the `__` columns (lp__, accept_stat__, …), each
#                          draws × chains
#   variational_params(r)  Variational: the approximation's mean
#   stan_metadata(r)            settings, step sizes, metrics, timing per chain
#   table(r)               a Tables.jl column table (also `DataFrame(r)`)

"""
    stan_csvs(r::StanResult) -> Vector{StanCSV}

The parsed output file of each chain. Parsed once and kept with the result.
For `GenerateQuantities`, each file is joined with its fitted parameters.
"""
function stan_csvs(r::StanResult)
    r.cache[] === nothing || return r.cache[]
    r.cache[] = read_outputs(r)
end

read_outputs(r::StanResult) = [read_stan_csv(f) for f in r.output_files]

function read_outputs(r::StanResult{GenerateQuantities})
    fitted = fitted_files(r.method.fitted_params)    # one per chain
    map(enumerate(r.output_files)) do (i, f)
        join_gq(read_stan_csv(fitted[min(i, length(fitted))]), read_stan_csv(f))
    end
end

# The fitted draws plus the new generated quantities (replacing any with
# the same name in the fitted file).
function join_gq(fit::StanCSV, gq::StanCSV)
    size(fit.data, 1) == size(gq.data, 1) || error(
        "$(gq.file) has $(size(gq.data, 1)) rows but $(fit.file) has $(size(fit.data, 1))")
    new = Set(v.name for v in gq.variables)
    keep = [i for (i, c) in enumerate(fit.column_names) if !(base_name(c) in new)]
    names = [fit.column_names[keep]; gq.column_names]
    StanCSV(gq.file, names, parse_variables(names), [fit.data[:, keep] gq.data],
        fit.config, fit.adaptation_row, fit.stepsize, fit.inv_metric,
        fit.timing, gq.messages)
end

"""
    column_names(r::StanResult) -> Vector{String}

The output columns, as in the CSV header (e.g. `"lp__"`, `"theta"`, `"b.1"`).
"""
column_names(r::StanResult) = stan_csvs(r)[1].column_names

# Rows of one file that are draws.
# Rows of one file that are draws. `warmup` is false (draws only), true
# (warmup and draws) or :only (saved warmup only; used for InferenceData).
function draw_rows(r::StanResult, c::StanCSV; warmup::Union{Bool,Symbol} = false)
    n = size(c.data, 1)
    # Row 1 of a Variational CSV is the mean, not a draw; a GenerateQuantities
    # run on Variational draws has it too (its config is the fitted file's).
    (r.method isa Variational || get(c.config, "method", nothing) == "variational") &&
        return 2:n
    nwarm = warmup_rows(r.method, c)
    warmup === :only ? (1:nwarm) : warmup === true ? (1:n) : ((nwarm + 1):n)
end

warmup_rows(::StanMethod, ::StanCSV) = 0
warmup_rows(::Union{Sample,GenerateQuantities}, c::StanCSV) =
    c.adaptation_row > 0 ? c.adaptation_row - 1 :
    get(c.config, "sample.save_warmup", false) == true ?
        cld(get(c.config, "sample.num_warmup", 1000), get(c.config, "sample.thin", 1)) : 0

"""
    draws(r::StanResult; warmup = false) -> Array{Float64,3}

All output columns as a draws × columns × chains array (the v10 `:array`
layout, as in MCMCChains). Column order is [`column_names(r)`](@ref).

`warmup = true` includes saved warmup draws (`Sample(save_warmup = true)`).
For `Variational` the first CSV row (the mean) is left out; see
[`variational_params`](@ref). For `Optimize` with `save_iterations` every
iteration is a row, the optimum last.
"""
function draws(r::StanResult; warmup::Union{Bool,Symbol} = false)
    r.method isa Diagnose && throw(ArgumentError(
        "Diagnose has no draws; use table(result) for the gradient comparison"))
    csvs = stan_csvs(r)
    blocks = [c.data[draw_rows(r, c; warmup), :] for c in csvs]
    n = size(blocks[1], 1)
    all(b -> size(b, 1) == n, blocks) ||
        error("chains have different numbers of draws: $(map(b -> size(b, 1), blocks))")
    cat(blocks...; dims = 3)
end

"""
    stan_variable(r::StanResult, name; warmup = false) -> Array

One variable of the program, shaped as declared: an array of size
`(ndraws, dims...)` with all chains stacked (chain 1's draws first). Scalars
give a `Vector`, complex variables `Complex` values, tuples `Tuple`s.
Values declared `int` are `Int`.

For `Optimize` the value at the optimum (last row) is returned, without the
draws dimension.
"""
function stan_variable(r::StanResult, name; warmup::Union{Bool,Symbol} = false)
    v = find_variable(r, name)
    x = extract(v, stacked_data(r; warmup); type = declared_type(r, v.name))
    r.method isa Optimize ? optimum(x) : x
end

function optimum(x::AbstractArray)
    last_row = selectdim(x, 1, size(x, 1))
    ndims(x) == 1 ? last_row[] : copy(last_row)
end

stacked_data(r::StanResult; warmup = false) =
    reduce(vcat, [c.data[draw_rows(r, c; warmup), :] for c in stan_csvs(r)])

function find_variable(r::StanResult, name)
    s = string(name)
    for v in stan_csvs(r)[1].variables
        v.name == s && return v
    end
    throw(ArgumentError("no variable `$s` in the output; there are: " *
        join((v.name for v in stan_csvs(r)[1].variables), ", ")))
end

is_method_column(name) = endswith(name, "__")

# Declared types of the program's outputs, from `stanc --info`: "int", "real",
# "complex", … or, for a tuple, a Vector with one Dict per element.
function declared_types(r::StanResult)
    info = r.model.info
    types = Dict{String,Any}()
    info === nothing && return types
    for block in ("parameters", "transformed parameters", "generated quantities")
        for (name, spec) in get(info, block, Dict{String,Any}())
            types[name] = spec["type"]
        end
    end
    types
end
declared_type(r::StanResult, name) = get(declared_types(r), name, nothing)

"""
    stan_variables(r::StanResult; warmup = false, include_internals = false,
                   by_chain = false) -> NamedTuple

Every program variable, each as from [`stan_variable`](@ref), in one
`NamedTuple`.

* `include_internals = true`: also CmdStan's `__` columns (`lp__`,
  `treedepth__`, …); `treedepth__`, `n_leapfrog__` and similar are `Int`,
  `divergent__` is `Bool`.
* `by_chain = false`: each value is `(ndraws, dims...)` with chains stacked
  (v10's `:namedtuple`, but with draws first).
* `by_chain = true`: each value is `(draws, chains, dims...)` (v10's
  `:permuted_namedtuples`).

Variables declared `int` are `Int` (also inside tuples). For `Optimize`,
each value is the optimum (the last row), as from `stan_variable`.
"""
function stan_variables(r::StanResult; warmup::Union{Bool,Symbol} = false,
        include_internals::Bool = false, by_chain::Bool = false)
    nt = all_variables(r; warmup, include_internals, by_chain = by_chain && !(r.method isa Optimize))
    r.method isa Optimize ? map(optimum, nt) : nt
end

"""
    method_variables(r::StanResult; warmup = false) -> NamedTuple

CmdStan's own columns (names ending in `__`: `lp__`, `accept_stat__`,
`stepsize__`, `treedepth__`, …), each a draws × chains matrix.
"""
function method_variables(r::StanResult; warmup::Union{Bool,Symbol} = false)
    d = draws(r; warmup)
    names = column_names(r)
    idx = findall(is_method_column, names)
    NamedTuple{Tuple(Symbol.(names[idx]))}(Tuple(d[:, i, :] for i in idx))
end

"""
    variational_params(r::StanResult{Variational}) -> NamedTuple

The mean of the variational approximation (the first row CmdStan writes).
"""
function variational_params(r::StanResult{Variational})
    c = stan_csvs(r)[1]
    vars = filter(v -> !is_method_column(v.name), c.variables)
    NamedTuple{Tuple(Symbol(v.name) for v in vars)}(
        Tuple(optimum(extract(v, c.data[1:1, :])) for v in vars))
end

"""
    stan_metadata(r::StanResult) -> NamedTuple

* `config`: CmdStan's settings (first chain), see [`StanCSV`](@ref)
* `stepsize`, `inv_metric`, `timing`: one entry per chain
* `variables`: the parsed `StanVariable`s
* `num_warmup_draws`: saved warmup rows per chain
"""
function stan_metadata(r::StanResult)
    r.method isa Diagnose && return (; config = read_diagnose(r.output_files[1]).config)
    csvs = stan_csvs(r)
    (; config = csvs[1].config,
       stepsize = [c.stepsize for c in csvs],
       inv_metric = [c.inv_metric for c in csvs],
       timing = [c.timing for c in csvs],
       variables = csvs[1].variables,
       num_warmup_draws = [warmup_rows(r.method, c) for c in csvs])
end

"""
    metric(r::StanResult{Sample}) -> Vector

The adapted metric of each chain, read from the JSON files CmdStan writes
with `Sample(save_metric = true)`: `Dict`s with `"stepsize"`,
`"metric_type"` and `"inv_metric"`.
"""
function metric(r::StanResult{Sample})
    files = run_files(r, "_metric", ".json")
    isempty(files) && throw(ArgumentError(
        "no metric files: run with Sample(save_metric = true)"))
    [JSON.parsefile(f; dicttype = Dict{String,Any}) for f in files]
end

"""
    cmdstan_config(r::StanResult) -> Dict

The JSON file CmdStan writes with `OutputSettings(save_cmdstan_config = true)`.
"""
function cmdstan_config(r::StanResult)
    files = run_files(r, "_config", ".json")
    isempty(files) && throw(ArgumentError(
        "no config file: run with output = OutputSettings(save_cmdstan_config = true)"))
    JSON.parsefile(files[1]; dicttype = Dict{String,Any})
end

run_base(r::StanResult) =
    joinpath(r.model.tmpdir, "$(r.model.name)_$(method_name(r))_run$(r.run_id)")

# Files of this run with `tag` in the name, ordered by chain number. The prefix
# must be followed by `_` or `.`: run1's files are not run10's.
function run_files(r::StanResult, tag, ext)
    prefix = basename(run_base(r))
    ours(f) = startswith(f, prefix * "_") || startswith(f, prefix * ".")
    fs = filter(f -> ours(f) && occursin(tag, f) && endswith(f, ext),
                readdir(r.model.tmpdir))
    chain_no(f) = (m = match(r"_(\d+)\.[a-z]+$", f); m === nothing ? 0 : parse(Int, m[1]))
    joinpath.(r.model.tmpdir, sort(fs; by = chain_no))
end

# --- diagnose ---------------------------------------------------------------------

"""
    read_diagnose(file) -> NamedTuple

Parse `method=diagnose` output: `log_prob`, the gradient comparison table
(`param_idx`, `value`, `model`, `finite_diff`, `error`) and `config`.
"""
function read_diagnose(file::AbstractString)
    lines = readlines(file)
    lp = nothing
    cols = (param_idx = Int[], value = Float64[], model = Float64[],
            finite_diff = Float64[], error = Float64[])
    in_table = false
    for line in lines
        text = strip(lstrip(line, '#'))
        m = match(r"Log probability\s*=\s*(\S+)", text)
        if m !== nothing
            lp = parse(Float64, m[1])
        elseif startswith(text, "param idx")
            in_table = true
        elseif in_table
            f = split(text)
            length(f) == 5 || (in_table = false; continue)
            push!(cols.param_idx, parse(Int, f[1]))
            for (k, s) in zip((:value, :model, :finite_diff, :error), f[2:5])
                push!(getfield(cols, k), parse(Float64, s))
            end
        end
    end
    header = filter(l -> startswith(l, '#'), lines)
    (; log_prob = lp, gradients = cols, config = parse_config(header))
end

# --- tables -------------------------------------------------------------------------

"""
    table(r::StanResult; warmup = false) -> NamedTuple of vectors

A column table (works with Tables.jl, e.g. `DataFrame(table(r))`, or just
`DataFrame(r)`): `chain` and `draw` columns, then every CSV column.
Columns of values declared `int` are `Int`.
For `Diagnose`, the gradient comparison table.
"""
function table(r::StanResult; warmup::Union{Bool,Symbol} = false)
    r.method isa Diagnose && return read_diagnose(r.output_files[1]).gradients
    d = draws(r; warmup)
    n, _, nch = size(d)
    names = Symbol.(column_names(r))
    flat = reshape(permutedims(d, (1, 3, 2)), n * nch, length(names))
    types = declared_types(r)
    ints = Set(Iterators.flatten(int_columns(v, get(types, v.name, nothing))
                                 for v in stan_csvs(r)[1].variables))
    col(j) = j in ints ? as_int(flat[:, j]) : typed_column(names[j], flat[:, j])
    NamedTuple{(:chain, :draw, names...)}((
        repeat(1:nch; inner = n), repeat(1:n; outer = nch),
        (col(j) for j in eachindex(names))...))
end

# CmdStan's integer and boolean columns get their natural type.
const INT_COLUMNS = (:treedepth__, :n_leapfrog__, :path__, :converged__)
typed_column(name::Symbol, x) =
    name in INT_COLUMNS ? round.(Int, x) : name === :divergent__ ? collect(Bool, x .!= 0) : x

# Every variable over all rows (also for Optimize): stan_variables without
# picking the optimum. Used by the DataFrame and InferenceObjects extensions.
function all_variables(r::StanResult; warmup::Union{Bool,Symbol} = false,
        by_chain::Bool = false, include_internals::Bool = true)
    csvs = stan_csvs(r)
    data = stacked_data(r; warmup)
    nch = length(csvs)
    vars = filter(v -> include_internals || !is_method_column(v.name), csvs[1].variables)
    types = declared_types(r)
    vals = map(vars) do v
        x = extract(v, data; type = get(types, v.name, nothing))
        v.kind === :real && isempty(v.dims) && (x = typed_column(Symbol(v.name), x))
        by_chain ? reshape(x, size(x, 1) ÷ nch, nch, v.dims...) : x
    end
    NamedTuple{Tuple(Symbol(v.name) for v in vars)}(Tuple(vals))
end

Tables.istable(::Type{<:StanResult}) = true
Tables.columnaccess(::Type{<:StanResult}) = true
Tables.columns(r::StanResult) = table(r)

# --- stansummary --------------------------------------------------------------------

"""
    stan_summary(r::StanResult; percentiles = nothing, sig_figs = nothing,
                 print = false) -> NamedTuple of vectors
    stan_summary(files; percentiles, sig_figs, print)

Run CmdStan's `stansummary` on the draws: mean, MCSE, sd, MAD, percentiles,
ESS (bulk and tail) and R̂ per column. Returns a column table with `name` first
(the names `stansummary` uses, e.g. `"b[1]"`). `print = true` also shows
`stansummary`'s text report.

`files` is a path or a `Vector` of paths to CmdStan output CSVs, one per
chain: CSVs from an earlier session, from CmdStanPy or cmdstanr, or copied
from elsewhere. They are read as `stansummary` reads them (saved warmup draws
are left out); `stansummary` comes from the CmdStan in use
([`cmdstan_home`](@ref)).

For methods with draws other than `Sample` (`Pathfinder`, `Laplace`, …) ESS
and R̂ are not meaningful. Complex variables are left out: `stansummary` in
CmdStan 2.40 hangs on them.
"""
function stan_summary(r::StanResult; percentiles = nothing, sig_figs = nothing,
        print::Bool = false)
    r.method isa Union{Diagnose,LogProb,Optimize} && throw(ArgumentError(
        "stansummary needs draws; method=$(method_name(r)) has none"))
    run_stansummary(r.model.cmdstan_home, r.output_files, run_base(r);
                    percentiles, sig_figs, print)
end

stan_summary(file::AbstractString; kwargs...) = stan_summary([file]; kwargs...)

function stan_summary(files::AbstractVector{<:AbstractString}; percentiles = nothing,
        sig_figs = nothing, print::Bool = false)
    isempty(files) && throw(ArgumentError("stan_summary: no files given"))
    for f in files
        isfile(f) || throw(ArgumentError("stan_summary: file not found: $f"))
        method = csv_method(f)
        method in ("diagnose", "log_prob", "optimize") && throw(ArgumentError(
            "stansummary needs draws; $f is a method=$method output"))
    end
    home = cmdstan_home()
    check_cmdstan_version(home)
    run_stansummary(home, String.(abspath.(files)), joinpath(mktempdir(), "stan");
                    percentiles, sig_figs, print)
end

# The `method = …` line of a CmdStan CSV header ("" if there is none).
function csv_method(file)
    for line in eachline(file)
        startswith(line, '#') || break
        m = match(r"^#\s*method = ([a-z_]+)", line)
        m === nothing || return String(m[1])
    end
    ""
end

# Run bin/stansummary on `files`; its CSV and any temporary inputs are
# written next to `base` (`<base>_summary.csv`).
function run_stansummary(home, files, base; percentiles = nothing, sig_figs = nothing,
        print::Bool = false)
    exe = joinpath(home, "bin", Sys.iswindows() ? "stansummary.exe" : "stansummary")
    inputs = summary_inputs(files, base)
    opts = String[]
    percentiles === nothing || push!(opts, "--percentiles=" * join(percentiles, ","))
    sig_figs === nothing || push!(opts, "--sig_figs=$sig_figs")
    out = base * "_summary.csv"
    rm(out; force = true)
    err = IOBuffer()
    report = IOBuffer()
    @debug "Running stansummary" inputs
    ok = success(pipeline(ignorestatus(cmdstan_cmd(`$exe $opts --csv_filename=$out $inputs`, home));
                          stdout = report, stderr = err))
    ok || error("stansummary failed:\n" * String(take!(err)))
    print && Base.print(String(take!(report)))
    read_summary_csv(out)
end

# The column header of a CmdStan CSV: its first line that is not a comment.
function csv_header(file)
    for line in eachline(file)
        startswith(line, '#') || isempty(strip(line)) || return split(line, ',')
    end
    String[]
end

# stansummary 2.40 hangs on complex columns: give it copies without them.
function summary_inputs(files, base)
    vars = parse_variables(csv_header(files[1]))
    any(v -> v.kind === :complex, vars) || return files
    drop = Set(Iterators.flatten(v.cols for v in vars if v.kind === :complex))
    map(enumerate(files)) do (i, src)
        dst = base * "_summary_input_$i.csv"
        open(dst, "w") do io
            for line in eachline(src)
                if startswith(line, '#') || isempty(strip(line))
                    println(io, line)
                else
                    f = split(line, ',')
                    println(io, join((f[j] for j in eachindex(f) if !(j in drop)), ','))
                end
            end
        end
        dst
    end
end

function read_summary_csv(file)
    lines = filter(l -> !startswith(l, '#') && !isempty(strip(l)), readlines(file))
    header = csv_fields(lines[1])
    rows = [csv_fields(l) for l in lines[2:end]]
    keys = Tuple(Symbol(h == "" ? "name" : h) for h in header)
    cols = map(eachindex(header)) do j
        j == 1 ? [r[1] for r in rows] :
                 [something(tryparse(Float64, r[j]), NaN) for r in rows]
    end
    NamedTuple{keys}(Tuple(cols))
end

# Split one CSV line, honoring double quotes: stansummary quotes names, and
# matrix names contain commas ("M[1,2]").
function csv_fields(line::AbstractString)
    fields = String[]
    buf = IOBuffer()
    quoted = false
    for c in line
        if c == '"'
            quoted = !quoted
        elseif c == ',' && !quoted
            push!(fields, String(take!(buf)))
        else
            write(buf, c)
        end
    end
    push!(fields, String(take!(buf)))
    fields
end

# --- implemented by package extensions ---------------------------------------------

"""
    inferencedata(r::StanResult; include_warmup = true, log_likelihood_var = nothing,
                  posterior_predictive_var = nothing, predictions_var = nothing,
                  kwargs...) -> InferenceObjects.InferenceData

Needs `using InferenceObjects`. Posterior and `sample_stats` groups (ArviZ
names: `lp`, `acceptance_rate`, `step_size`, `tree_depth`, `n_steps`,
`diverging`, `energy`), plus `log_likelihood`, `posterior_predictive` and
`predictions` groups from the named variables. Saved warmup draws go to
`warmup_*` groups. Tuple variables are left out, and a complex variable `z`
becomes `z_real` and `z_imag`. `kwargs` go to
`InferenceObjects.from_namedtuple` (e.g. `dims`, `coords`).
"""
function inferencedata end
