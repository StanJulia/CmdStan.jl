# Turn Stan CSV column names back into variables with their shapes.
# Ported from StanIO.jl (itself a port of Python's stanio), with complex
# numbers added and tuple extraction rewritten.
#
# Column naming in Stan CSV files:
#   theta                  scalar
#   b.1, b.2               vector / array; containers in column-major order
#   M.1.1, M.2.1, M.1.2    matrix (column-major, like Julia)
#   z.real, z.imag         complex (also z.1.real, z.1.imag, ...)
#   t:1, t:2.1, t:2.2      tuple; t.1:1, t.1:2, t.2:1 ... for arrays of tuples

"""
    StanVariable

One variable of a Stan program as found in a CSV header.

* `name`
* `cols`: its columns, relative to the start of the enclosing tuple element
  (absolute for top-level variables)
* `dims`: container dimensions, `()` for a scalar
* `kind`: `:real`, `:complex` or `:tuple`
* `elements`: for tuples, the tuple's elements (with `cols` relative to the
  start of one tuple)
"""
struct StanVariable
    name::String
    cols::UnitRange{Int}
    dims::Tuple{Vararg{Int}}
    kind::Symbol
    elements::Vector{StanVariable}
end

base_name(col::AbstractString) = String(split(col, (':', '.'); limit = 2)[1])

function Base.show(io::IO, v::StanVariable)
    print(io, "StanVariable(", v.name, ", ", v.kind)
    isempty(v.dims) || print(io, ", dims=", v.dims)
    print(io, ", cols=", v.cols, ")")
end

"""
    parse_variables(column_names) -> Vector{StanVariable}

Group Stan CSV column names into variables with their shapes and kinds.
"""
function parse_variables(header::AbstractVector{<:AbstractString})
    vars = StanVariable[]
    isempty(header) && return vars
    start = 1
    name = base_name(header[1])
    for i in eachindex(header)
        last_col = i == lastindex(header)
        if last_col || base_name(header[i+1]) != name
            push!(vars, make_variable(name, header[start:i], start))
            if !last_col
                start = i + 1
                name = base_name(header[i+1])
            end
        end
    end
    vars
end

function make_variable(name, cols, start)
    final = cols[end]
    range = start:(start + length(cols) - 1)
    if occursin(':', final)
        # tuple: dims come from the part before the first ':'
        dims = Tuple(parse.(Int, split(split(final, ':'; limit = 2)[1], '.')[2:end]))
        per_tuple = length(cols) ÷ max(1, prod(dims))
        # strip `name[.i.j]:` so each tuple element reads like a variable
        inner = ["el_" * split(c, ':'; limit = 2)[2] for c in cols[1:per_tuple]]
        StanVariable(name, range, dims, :tuple, parse_variables(inner))
    else
        parts = split(final, '.')[2:end]
        if !isempty(parts) && parts[end] in ("real", "imag")
            StanVariable(name, range, Tuple(parse.(Int, parts[1:end-1])), :complex, StanVariable[])
        else
            StanVariable(name, range, Tuple(parse.(Int, parts)), :real, StanVariable[])
        end
    end
end

"""
    extract(v::StanVariable, data::AbstractMatrix; offset = 0, type = nothing) -> Array

Values of `v` from `data` (draws × columns): an array of size
`(ndraws, v.dims...)`. Complex variables give `Complex{Float64}`, tuples give
`Tuple`s whose elements are scalars or arrays.

`type` is the declared type from `stanc --info` (`"int"`, `"real"`, … or, for
a tuple, one `Dict` per element). Values declared `int` become `Int`.
"""
function extract(v::StanVariable, data::AbstractMatrix; offset::Int = 0, type = nothing)
    n = size(data, 1)
    cols = v.cols .+ offset
    if v.kind === :real
        x = reshape(data[:, cols], n, v.dims...)
        return type == "int" ? as_int(x) : x
    elseif v.kind === :complex
        block = data[:, cols]
        z = complex.(block[:, 1:2:end], block[:, 2:2:end])
        return reshape(z, n, v.dims...)
    end
    # tuples: one tuple occupies `per` consecutive columns
    nel = prod(v.dims; init = 1)
    per = length(v.cols) ÷ nel
    out = Array{Tuple}(undef, n, v.dims...)
    flat = reshape(out, n, nel)
    for k in 1:nel
        base = first(cols) - 1 + (k - 1) * per
        parts = [extract(e, data; offset = base, type = element_type(type, i))
                 for (i, e) in enumerate(v.elements)]
        for d in 1:n
            flat[d, k] = Tuple(isempty(e.dims) ? p[d] : p[d, ntuple(_ -> Colon(), length(e.dims))...]
                               for (e, p) in zip(v.elements, parts))
        end
    end
    map(identity, out)       # concrete element type, e.g. Tuple{Int, Float64}
end

# Ints are written exactly in Stan CSV; keep Float64 if a value is not whole.
as_int(x::AbstractArray) = all(isinteger, x) ? round.(Int, x) : x

element_type(type::AbstractVector, i) = i <= length(type) ? type[i]["type"] : nothing
element_type(type, i) = nothing

"""
    int_columns(v::StanVariable, type) -> Vector{Int}

The CSV columns of `v` that hold values declared `int` (for tuples, those of
`int` elements in every tuple).
"""
function int_columns(v::StanVariable, type; offset::Int = 0)
    cols = v.cols .+ offset
    v.kind === :real && return type == "int" ? collect(cols) : Int[]
    v.kind === :tuple || return Int[]
    nel = prod(v.dims; init = 1)
    per = length(v.cols) ÷ nel
    out = Int[]
    for k in 1:nel, (i, e) in enumerate(v.elements)
        append!(out, int_columns(e, element_type(type, i); offset = first(cols) - 1 + (k - 1) * per))
    end
    out
end
