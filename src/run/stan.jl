"""
    stan(model::StanModel, method::StanMethod = Sample();
         data = nothing, init = nothing, seed = nothing,
         num_chains = 1, num_threads = nothing,
         output = OutputSettings(), show_logging = false,
         check_data = true) -> StanResult

Run any CmdStan method on a compiled model. `data`/`init` may be a `Dict`,
a `NamedTuple` (written to JSON), or a path to an existing JSON file. `init`
may also be a number (CmdStan's uniform init radius).

With `check_data = true`, `data` is checked against the program's `data`
block first (see [`check_data`](@ref)). An older CmdStan than the method needs
gives an error before anything runs.

Chains use CmdStan's own `num_chains` (one process, `num_threads` C++ threads)
for methods that support it. Running several Julia-level processes, as v10
does, is plan phase 2.
"""
function stan(model::StanModel, method::StanMethod = Sample();
        data = nothing, init = nothing, seed = nothing,
        num_chains::Int = 1, num_threads = nothing,
        output::OutputSettings = OutputSettings(),
        show_logging::Bool = false,
        check_data::Bool = true)

    isfile(model.exec_path) && model.info !== nothing || compile!(model)
    check_cmdstan_version(model, method)
    check_data && CmdstanJ.check_data(model, data)
    name = method_name(method)
    base = output_base(model) * "_" * name

    data_file = write_input(data, base * "_data.json")
    init_arg = init isa Real ? init : write_input(init, base * "_init.json")

    output_file = base * ".csv"
    diag_file = output.diagnostic_file ? base * "_diagnostic.csv" : nothing
    prof_file = output.profile_file ? base * "_profile.csv" : nothing
    log_file = base * ".log"

    cmd = cmdline(model, method; data_file, init = init_arg, seed,
        output_file, diagnostic_file = diag_file, profile_file = prof_file,
        output, num_chains = supports_chains(method) ? num_chains : nothing,
        num_threads)

    out = show_logging ? `tee $log_file` : log_file
    proc = run(pipeline(ignorestatus(cmd); stdout = out, stderr = out))

    StanResult(model, method, cmd, proc.exitcode,
        output_files(output_file, supports_chains(method) ? num_chains : 1),
        log_file, diag_file, prof_file)
end

write_input(::Nothing, path) = nothing
write_input(file::AbstractString, path) = (isfile(file) || error("file not found: $file"); file)
function write_input(x::Union{AbstractDict,NamedTuple}, path)
    open(io -> JSON.print(io, x), path, "w")
    path
end

# With num_chains = N > 1 CmdStan writes `<base>_1.csv … <base>_N.csv`.
function output_files(file, n)
    n == 1 && return [file]
    root, ext = splitext(file)
    ["$(root)_$(i)$(ext)" for i in 1:n]
end

function check_cmdstan_version(model::StanModel, method::StanMethod)
    v = cmdstan_version(model.cmdstan_home)
    need = min_cmdstan_version(method)
    v === nothing || v >= need || throw(ArgumentError(
        "method=$(method_name(method)) needs CmdStan ≥ $need; " *
        "$(model.cmdstan_home) is CmdStan $v"))
    nothing
end
