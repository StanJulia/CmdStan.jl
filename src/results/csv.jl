"""
    StanCSV

One CmdStan output CSV file, read by [`read_stan_csv`](@ref).

* `file`, `column_names`, `variables` (`Vector{StanVariable}`)
* `data`: draws × columns `Matrix{Float64}`
* `config`: CmdStan's settings from the header comments, as a flat `Dict`
  with dotted keys, e.g. `"sample.num_warmup" => 1000`,
  `"sample.adapt.delta" => 0.8`, `"random.seed" => 1`, `"model" => "x_model"`
* `adaptation_row`: rows before this one are warmup (0 when no
  `# Adaptation terminated` comment was seen)
* `stepsize`, `inv_metric`: adapted values when the file has them
* `timing`: `Dict` of elapsed seconds, e.g. `"Warm-up"`, `"Sampling"`, `"Total"`
* `messages`: the remaining comment lines after the column names
"""
struct StanCSV
    file::String
    column_names::Vector{String}
    variables::Vector{StanVariable}
    data::Matrix{Float64}
    config::Dict{String,Any}
    adaptation_row::Int
    stepsize::Union{Nothing,Float64}
    inv_metric::Union{Nothing,Vector{Float64},Matrix{Float64}}
    timing::Dict{String,Float64}
    messages::Vector{String}
end

function Base.show(io::IO, c::StanCSV)
    print(io, "StanCSV(\"", basename(c.file), "\", ", size(c.data, 1), " rows, ",
          length(c.column_names), " columns)")
end

"""
    read_stan_csv(file) -> StanCSV

Read a CmdStan output CSV: the header comments (settings), the column names,
the numbers, and the adaptation and timing comments in between.
"""
function read_stan_csv(file::AbstractString)
    isfile(file) || throw(ArgumentError("CmdStan output file not found: $file"))
    header_comments = String[]
    later_comments = String[]
    names = String[]
    rows = Vector{Float64}[]
    adaptation_row = 0
    for raw in eachline(file)
        line = rstrip(raw)
        isempty(line) && continue
        if startswith(line, '#')
            if isempty(names)
                push!(header_comments, line)
            else
                push!(later_comments, line)
                if occursin("Adaptation terminated", line)
                    adaptation_row = length(rows) + 1
                end
            end
        elseif isempty(names)
            names = String.(strip.(split(line, ',')))
        else
            push!(rows, parse_row(line, length(names), file))
        end
    end
    data = isempty(rows) ? zeros(0, length(names)) : permutedims(reduce(hcat, rows))
    stepsize, inv_metric = parse_adaptation(later_comments)
    StanCSV(String(file), names, parse_variables(names), data,
        parse_config(header_comments), adaptation_row, stepsize, inv_metric,
        parse_timing(later_comments), later_comments)
end

function parse_row(line, n, file)
    fields = split(line, ',')
    length(fields) == n ||
        error("$file: a row has $(length(fields)) values, the header has $n columns")
    v = Vector{Float64}(undef, n)
    for (i, f) in enumerate(fields)
        v[i] = parse(Float64, strip(f))
    end
    v
end

# `#   key = value (Default)` lines; indentation gives the nesting. A line
# without `=` (e.g. `#   sample`) opens a group.
function parse_config(lines)
    config = Dict{String,Any}()
    stack = Tuple{Int,String}[]           # (indent, group name)
    for line in lines
        body = line[2:end]
        isempty(strip(body)) && continue
        indent = length(body) - length(lstrip(body))
        text = strip(body)
        while !isempty(stack) && stack[end][1] >= indent
            pop!(stack)
        end
        prefix = join((s[2] for s in stack), '.')
        if occursin('=', text)
            key, val = strip.(split(text, '='; limit = 2))
            config[isempty(prefix) ? key : prefix * "." * key] =
                config_value(replace(val, r"\s*\(Default\)$" => ""))
        else
            push!(stack, (indent, String(text)))
        end
    end
    config
end

function config_value(s::AbstractString)
    s == "true" && return true
    s == "false" && return false
    i = tryparse(Int, s)
    i === nothing || return i
    f = tryparse(Float64, s)
    f === nothing || return f
    String(s)
end

function parse_adaptation(lines)
    stepsize = nothing
    metric_rows = Vector{Float64}[]
    in_metric = false
    for line in lines
        text = strip(line[2:end])
        m = match(r"^Step size = (\S+)", text)
        if m !== nothing
            stepsize = parse(Float64, m[1])
        elseif occursin("inverse mass matrix", text)
            in_metric = true
        elseif in_metric
            vals = tryparse.(Float64, strip.(split(text, ',')))
            if isempty(text) || any(isnothing, vals)
                in_metric = false
            else
                push!(metric_rows, Float64.(vals))
            end
        end
    end
    inv_metric = isempty(metric_rows) ? nothing :
        length(metric_rows) == 1 ? metric_rows[1] : permutedims(reduce(hcat, metric_rows))
    stepsize, inv_metric
end

function parse_timing(lines)
    t = Dict{String,Float64}()
    for line in lines
        m = match(r"([0-9.eE+-]+) seconds \(([^)]+)\)", line)
        m === nothing || (t[m[2]] = parse(Float64, m[1]))
    end
    t
end
