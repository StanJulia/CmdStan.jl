# CmdStan's own argument tree, from `<model> help-all`: used to check the
# method structs against it (tests) and the values a user sets (in `stan`).

"""
    CmdStanArgument

One argument from CmdStan's `help-all` tree.

* `path`: its place in the tree, e.g. `"sample.adapt.delta"` or
  `"sample.algorithm.hmc.engine.nuts.max_depth"`
* `type`: `"int"`, `"unsigned int"`, `"double"`, `"boolean"`,
  `"list element"` (a choice) or `"string"`
* `valid`: CmdStan's "Valid values" text, e.g. `"0.100000 <= delta <= 1.000000"`
* `default`: CmdStan's default as text (`""` if none)
"""
struct CmdStanArgument
    path::String
    type::String
    valid::String
    default::String
end

Base.show(io::IO, a::CmdStanArgument) =
    print(io, "CmdStanArgument(\"", a.path, "\", ", a.type, ", valid: ", a.valid,
          ", default: ", repr(a.default), ")")

"""
    parse_help_all(text) -> Vector{CmdStanArgument}

Parse the output of `<model> help-all`: every argument that takes a value,
with its path in the tree, type, valid values and default.
"""
function parse_help_all(text::AbstractString)
    args = CmdStanArgument[]
    stack = Tuple{Int,String}[]         # (indent, name) of the enclosing groups
    current = nothing                   # (path, type) of the argument being read
    valid = default = ""
    flush!() = current === nothing ||
        push!(args, CmdStanArgument(current[1], current[2], valid, default))
    for line in eachline(IOBuffer(text))
        m = match(r"^( *)([a-z_0-9]+)(?:=<([^>]+)>)?$", line)
        if m !== nothing
            flush!()
            current = nothing; valid = default = ""
            ind, name = length(m[1]), String(m[2])
            while !isempty(stack) && stack[end][1] >= ind
                pop!(stack)
            end
            path = join([last.(stack); name], ".")
            m[3] === nothing || (current = (path, String(m[3])))
            push!(stack, (ind, name))
            continue
        end
        s = strip(line)
        startswith(s, "Valid values:") && (valid = strip(s[length("Valid values:")+1:end]))
        startswith(s, "Defaults to") &&
            (default = strip(strip(s[length("Defaults to")+1:end]), '"'))
    end
    flush!()
    args
end

const ARGUMENT_TREES = Dict{Tuple{String,Any},Vector{CmdStanArgument}}()
const ARGUMENT_TREES_LOCK = ReentrantLock()

"""
    cmdstan_arguments(model::StanModel) -> Vector{CmdStanArgument}

CmdStan's argument tree, from the model executable's `help-all` (read once
per CmdStan installation and version).
"""
function cmdstan_arguments(model::StanModel)
    isfile(model.exec_path) || compile!(model)
    home = isempty(model.cmdstan_home) ? cmdstan_home() : model.cmdstan_home
    key = (realpath(home), cmdstan_version(home))
    lock(ARGUMENT_TREES_LOCK) do
        get!(ARGUMENT_TREES, key) do
            @debug "Reading help-all" model.exec_path
            cmd = cmdstan_cmd(`$(model.exec_path) help-all`, home)
            parse_help_all(read(ignorestatus(cmd), String))
        end
    end
end

# --- struct fields ↔ tree paths --------------------------------------------------

# Whether `a` is in method `name`'s branch: `method.<name>.…`.
function in_method(a::CmdStanArgument, name)
    parts = split(a.path, '.')
    length(parts) >= 3 && parts[1] == "method" && parts[2] == name
end

"""
    argument_fields(T, tree) -> Dict{String,Symbol}

Map each argument under method `T`'s branch of the tree to the field of `T`
that sets it: the field named `<group>_<argument>` if there is one (e.g.
`adapt_engaged`, `adapt_iter`), else the field named after the argument.
Arguments with no field are left out.
"""
function argument_fields(T::Type{<:StanMethod}, tree::AbstractVector{CmdStanArgument})
    name = method_name(T)
    fields = Set(fieldnames(T))
    d = Dict{String,Symbol}()
    for a in tree
        in_method(a, name) || continue
        parts = split(a.path, '.')
        leaf = Symbol(parts[end])
        grouped = length(parts) >= 4 ? Symbol(parts[end-1], "_", parts[end]) : nothing
        f = grouped in fields ? grouped : leaf in fields ? leaf : nothing
        f === nothing || (d[a.path] = f)
    end
    d
end

"""
    method_arguments(T, tree) -> Vector{CmdStanArgument}

The arguments in method `T`'s branch of CmdStan's tree.
"""
function method_arguments(T::Type{<:StanMethod}, tree::AbstractVector{CmdStanArgument})
    name = method_name(T)
    filter(a -> in_method(a, name), tree)
end

# --- checking values ------------------------------------------------------------

"""
Valid values where CmdStan's `help-all` text differs from what CmdStan itself
accepts (checked against CmdStan 2.40 by probing each bound; the tests repeat
that probe, so a CmdStan release that changes a rule fails them).
"""
const VALID_OVERRIDES = Dict(
    # help says `0 < x`, but CmdStan accepts 0
    "method.sample.num_samples"         => "0 <= num_samples",
    "method.sample.num_warmup"          => "0 <= num_warmup",
    "method.sample.adapt.init_buffer"   => "0 <= init_buffer",
    "method.sample.adapt.term_buffer"   => "0 <= term_buffer",
    "method.sample.adapt.window"        => "0 <= window",
    "method.laplace.draws"              => "0 <= draws",
    # help says `0.1 <= delta <= 1`, but CmdStan rejects 1
    "method.sample.adapt.delta"         => "0.1 <= delta < 1",
)

"CmdStan's valid values for `a`, corrected by [`VALID_OVERRIDES`](@ref CmdstanJ.VALID_OVERRIDES)."
valid_text(a::CmdStanArgument) = get(VALID_OVERRIDES, a.path, a.valid)

# `valid` text → a predicate on a number or a symbol, or `nothing` when the
# text is not a range or a list of choices (file paths, "All", …).
function valid_check(a::CmdStanArgument)
    v, name = valid_text(a), split(a.path, '.')[end]
    occursin("||", v) && return nothing
    num = raw"(-?[0-9.]+(?:e[+-]?[0-9]+)?)"
    op(o) = o == "<" ? (<) : o == "<=" ? (<=) : o == ">" ? (>) : (>=)
    if (m = match(Regex("^$num (<=?) $name (<=?) $num\$"), v)) !== nothing
        lo, hi = parse(Float64, m[1]), parse(Float64, m[4])
        return x -> x isa Real && op(m[2])(lo, x) && op(m[3])(x, hi)
    elseif (m = match(Regex("^$num (<=?) $name\$"), v)) !== nothing
        lo = parse(Float64, m[1])
        return x -> x isa Real && op(m[2])(lo, x)
    elseif (m = match(Regex("^$name (>=?) $num\$"), v)) !== nothing
        lo = parse(Float64, m[2])
        return x -> x isa Real && op(m[1])(x, lo)
    elseif a.type == "list element"
        choices = strip.(split(v, ','))
        return x -> string(x) in choices
    end
    nothing
end

"""
    check_arguments(model, method)

Check the values set in `method` against CmdStan's valid values (ranges and
choices from `help-all`), so an out-of-range value gives an `ArgumentError`
naming the field before CmdStan starts. Values that are files or results are
left to CmdStan.
"""
function check_arguments(model::StanModel, method::StanMethod)
    T = typeof(method)
    tree = cmdstan_arguments(model)
    fields = argument_fields(T, tree)
    for (path, f) in fields
        x = getfield(method, f)
        (x isa Real || x isa Symbol) || continue
        a = tree[findfirst(a -> a.path == path, tree)]
        ok = valid_check(a)
        ok === nothing && continue
        # A field can set the same argument in several branches (e.g. the
        # BFGS and L-BFGS tolerances); any branch that accepts it will do.
        others = [tree[i] for i in findall(b -> get(fields, b.path, nothing) == f, tree)]
        any(b -> (c = valid_check(b); c === nothing || c(x)), others) && continue
        throw(ArgumentError("$(nameof(T)): $f = $(repr(x)) is not valid for CmdStan's " *
            "$(a.path): valid values are $(valid_text(a))"))
    end
    nothing
end
