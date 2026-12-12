"""
    stan(model::StanModel, method::StanMethod = Sample();
         data = nothing, init = nothing, seed = nothing,
         num_chains = nothing, chains = nothing, num_threads = nothing,
         output = OutputSettings(), show_logging = false,
         check_data = true, async = false, throw_on_error = true) -> StanResult

Run any CmdStan method on a compiled model.

* `data`: a `Dict`, a `NamedTuple` (written to JSON) or a path to a JSON file.
  With `check_data = true` it is first checked against the program's `data`
  block (see [`check_data`](@ref)). All chains use the same data: a `Vector`
  of data sets (one per chain, as v10 allowed) is rejected, because chains fit
  to different data would be pooled as one posterior. Run one `stan` call per
  data set instead, e.g. `fetch.([stan(m; data = d, async = true) for d in datasets])`.
* `init`: the same kinds as `data`, a number (CmdStan's uniform init radius),
  a `Vector` of `Dict`/`NamedTuple` with one entry per chain, or an earlier
  result: each chain starts at a different random draw of a `Pathfinder`,
  `Laplace`, `Variational` or `Sample` result (reproducible with `seed`),
  or at the optimum of an `Optimize` result.
* `num_chains`: for methods that have chains, 4 by default for `Sample` (as
  in v10, CmdStanPy and cmdstanr); `GenerateQuantities` takes the number from
  its `fitted_params`. Other methods run one "chain".
* `chains`: how the chains run. By default they run in parallel: in one
  CmdStan process with `num_threads = num_chains` when the executable was
  built with `STAN_THREADS` (the default, see [`StanModel`](@ref)), otherwise
  as one process per chain.
  * `:cmdstan`: one CmdStan process using its own `num_chains`, with
    `num_threads` C++ threads (default `num_chains`, or 1 without
    `STAN_THREADS`, when the chains run one after another).
  * `:processes`: one CmdStan process per chain, all at once, as in v10. Each
    process has its own log file. `seed` is shared and the chain `id` differs,
    so the chains get different random streams.
* `num_threads`: C++ threads per CmdStan process, also used by `reduce_sum`
  and `map_rect`. More than 1 needs an executable built with `STAN_THREADS`.
* `show_logging`: also print CmdStan's output in the terminal. With
  `:processes`, each line starts with its chain number.
* `async = true`: start the run and return a [`StanRun`](@ref) at once.
  `fetch(run)` waits and gives the `StanResult`; `kill(run)` cancels it.
* Methods can take earlier results as inputs (`Laplace(mode = opt)`,
  `GenerateQuantities(fitted_params = fit)`, `LogProb(constrained_params = …)`);
  `stan` writes them to files first.
* `throw_on_error = true`: if CmdStan fails, throw a [`StanRunError`](@ref)
  showing the end of CmdStan's output. With `false`, return the `StanResult`,
  and check it with `success(result)`.

Method settings are checked against CmdStan's own valid values (from
`help-all`, see [`cmdstan_arguments`](@ref)) before anything runs, so
`Sample(delta = 1.5)` is an `ArgumentError` naming the field.

Every call gets a new run number, so output files are named like
`<model>_<method>_run<k>[_<chain>].csv` in `model.tmpdir`, and an earlier
result's files are never overwritten. A method that needs a newer CmdStan than
the one installed gives an error before anything runs.
"""
function stan(model::StanModel, method::StanMethod = Sample();
        data = nothing, init = nothing, seed = nothing,
        num_chains::Union{Nothing,Int} = nothing, chains::Union{Nothing,Symbol} = nothing,
        num_threads::Union{Nothing,Int} = nothing,
        output::OutputSettings = OutputSettings(),
        show_logging::Bool = false,
        check_data::Bool = true,
        async::Bool = false,
        throw_on_error::Bool = true)

    chains in (nothing, :cmdstan, :processes) ||
        throw(ArgumentError("chains must be :cmdstan or :processes, got :$chains"))
    num_chains === nothing || num_chains >= 1 ||
        throw(ArgumentError("num_chains must be ≥ 1, got $num_chains"))
    num_threads === nothing || num_threads >= 1 ||
        throw(ArgumentError("num_threads must be ≥ 1, got $num_threads"))
    reject_per_chain_data(data)
    isfile(model.exec_path) && model.info !== nothing || compile!(model)
    check_cmdstan_version(model, method)
    check_arguments(model, method)      # ranges and choices, from CmdStan's help-all
    check_data && CmdStan.check_data(model, data)

    run_id, base = reserve_run(model, method_name(method))
    method = prepare_method(method, model, base)
    implied = implied_chains(method)
    if implied !== nothing
        num_chains in (nothing, implied) || throw(ArgumentError(
            "num_chains = $num_chains, but the inputs of method=$(method_name(method)) have $implied chain(s)"))
        num_chains = implied
    end
    nchains = !supports_chains(method) ? 1 : something(num_chains, DEFAULT_NUM_CHAINS)
    chains, num_threads = parallel_settings(model, nchains, chains, num_threads)
    procs_mode = chains === :processes && nchains > 1

    data_file = write_input(data, base * "_data.json")
    init_arg, init_files = write_inits(init, base, nchains; model, seed)

    output_file = base * ".csv"
    diag_file = output.diagnostic_file ? base * "_diagnostic.csv" : nothing
    prof_file = output.profile_file ? base * "_profile.csv" : nothing
    common = (; data_file, seed, output, num_threads)

    if procs_mode
        cmds = [cmdline(model, method; common..., id = i,
                    init = length(init_files) == nchains ? init_files[i] : init_arg,
                    output_file = chain_file(output_file, i),
                    diagnostic_file = diag_file === nothing ? nothing : chain_file(diag_file, i),
                    profile_file = prof_file === nothing ? nothing : chain_file(prof_file, i))
                for i in 1:nchains]
        logs = [chain_file(base * ".log", i) for i in 1:nchains]
    else
        cmds = [cmdline(model, method; common..., init = init_arg, output_file,
                    diagnostic_file = diag_file, profile_file = prof_file,
                    num_chains = supports_chains(method) ? nchains : nothing)]
        logs = [base * ".log"]
    end

    job = StanRun(model, method, run_id)
    for (i, cmd) in enumerate(cmds)
        prefix = procs_mode ? "chain $i: " : ""
        @debug "Starting $(method_name(method)) run $run_id of `$(model.name)`" cmd
        start_logged!(job, cmd, logs[i], show_logging, prefix)
    end
    # The per-chain logs now hold the run number; drop the placeholder.
    procs_mode && rm(base * ".log"; force = true)
    job.task = @async begin
        t0 = time()
        foreach(wait, job.procs)
        codes, secs = map(returncode, job.procs), round(time() - t0; digits = 1)
        @debug "Finished $(method_name(method)) run $run_id of `$(model.name)`" codes secs
        foreach(wait, job.log_tasks)
        result = StanResult(model, method, run_id, procs_mode ? :processes : :cmdstan,
            cmds, map(returncode, job.procs),
            output_files(output_file, nchains), logs, data_file, init_files,
            diag_file === nothing ? String[] : output_files(diag_file, nchains),
            prof_file === nothing ? String[] :
                procs_mode ? output_files(prof_file, nchains) : [prof_file],
            job.cancelled)
        throw_on_error && !success(result) && throw(run_error(result))
        result
    end
    async ? job : fetch(job)
end

# --- async handle ----------------------------------------------------------------

"""
    StanRun

A CmdStan run started with `stan(...; async = true)`.

* `fetch(run)`: wait, then return the [`StanResult`](@ref), or throw its
  [`StanRunError`](@ref).
* `wait(run)`: wait without returning the result.
* `kill(run)`: stop all of the run's CmdStan processes. `fetch` then throws a
  `StanRunError` saying it was cancelled (or returns a result with
  `cancelled = true` when `throw_on_error = false`).
* `istaskdone(run)`: whether it has finished.
"""
mutable struct StanRun
    model::StanModel
    method::StanMethod
    run_id::Int
    procs::Vector{Base.Process}
    log_tasks::Vector{Task}
    task::Task
    cancelled::Bool
    StanRun(model, method, run_id) =
        new(model, method, run_id, Base.Process[], Task[], Task(() -> nothing), false)
end

function Base.fetch(r::StanRun)
    # Throw the task's own error outside the `catch`, so it is not shown
    # again as the cause of a TaskFailedException.
    err = try
        return fetch(r.task)
    catch e
        e isa TaskFailedException ? e.task.exception : rethrow()
    end
    throw(err)
end
Base.wait(r::StanRun) = (fetch(r); nothing)
Base.istaskdone(r::StanRun) = istaskdone(r.task)
function Base.kill(r::StanRun)
    r.cancelled = true
    for p in r.procs
        process_running(p) && kill(p)
    end
    nothing
end

function Base.show(io::IO, r::StanRun)
    state = istaskdone(r) ? "done" : r.cancelled ? "cancelling" : "running"
    print(io, "StanRun(", method_name(r.method), ", model=\"", r.model.name,
          "\", run=", r.run_id, ", ", state, ")")
end

# --- helpers ------------------------------------------------------------------------

const RUN_LOCK = ReentrantLock()

"""
Last run number handed out for each (tmpdir, model name, method). Shared by all
`StanModel`s, because several can use the same folder and name (a notebook
cell that runs again, or a `tmpdir` given by the user).
"""
const LAST_RUN = Dict{Tuple{String,String,String},Int}()

"""
Pick the next run number for `<model>_<method>` in `model.tmpdir`, one above
the highest used so far, and claim it by creating its log file, so concurrent
calls never share files. The folder is scanned only the first time a
(tmpdir, model, method) is seen in a session, so reserving stays fast with
thousands of runs; numbers of deleted runs are not reused.
"""
function reserve_run(model::StanModel, name::AbstractString)
    lock(RUN_LOCK) do
        key = (model.tmpdir, model.name, String(name))
        prefix = "$(model.name)_$(name)_run"
        k = get!(() -> highest_run(model.tmpdir, prefix), LAST_RUN, key) + 1
        LAST_RUN[key] = k
        base = joinpath(model.tmpdir, prefix * string(k))
        touch(base * ".log")
        k, base
    end
end

# Highest k among the files `<prefix><k>_…` and `<prefix><k>.…` in `dir`, or 0.
function highest_run(dir, prefix)
    k = 0
    for f in readdir(dir)
        startswith(f, prefix) || continue
        m = match(r"^(\d+)[_.]", SubString(f, ncodeunits(prefix) + 1))
        m === nothing || (k = max(k, parse(Int, m[1])))
    end
    k
end

# Start `cmd` with stdout and stderr going to one log file and, when `show`,
# also to the terminal (in Julia, so no external `tee` is needed).
function start_logged!(job::StanRun, cmd::Cmd, log_file, show::Bool, prefix)
    if !show
        io = open(log_file, "w")
        p = run(pipeline(ignorestatus(cmd); stdout = io, stderr = io); wait = false)
        push!(job.procs, p)
        push!(job.log_tasks, @async (wait(p); close(io)))
        return
    end
    pipe = Pipe()
    p = run(pipeline(ignorestatus(cmd); stdout = pipe, stderr = pipe); wait = false)
    close(pipe.in)
    push!(job.procs, p)
    io = open(log_file, "w")   # opened here, so the file exists on return
    push!(job.log_tasks, @async try
        for line in eachline(pipe)
            println(io, line)
            println(stdout, prefix, line)
        end
    finally
        close(io)
    end)
    nothing
end

returncode(p::Base.Process) = p.termsignal != 0 ? -Int(p.termsignal) : Int(p.exitcode)

"Chains `Sample` runs when `num_chains` is not given."
const DEFAULT_NUM_CHAINS = 4

# Run chains in parallel unless told otherwise: CmdStan's threads when the
# executable has them, else one process per chain. Returns (chains, num_threads).
function parallel_settings(model::StanModel, nchains, chains, num_threads)
    threads = threaded(model)
    if !threads && num_threads !== nothing && num_threads > 1
        throw(ArgumentError("num_threads = $num_threads, but model `$(model.name)` was built " *
            "without STAN_THREADS. Rebuild it with cpp_options = Dict(\"STAN_THREADS\" => true), " *
            "or use chains = :processes to run chains in parallel."))
    end
    if chains === nothing
        chains = nchains > 1 && !threads ? :processes : :cmdstan
    end
    if chains === :cmdstan && num_threads === nothing && nchains > 1 && threads
        num_threads = nchains
    end
    chains, num_threads
end

# v10 took `data = [d1, d2, …]`, one data set per chain. CmdStan.jl does not:
# the chains would sample different posteriors yet be summarized as one.
reject_per_chain_data(data) = nothing
reject_per_chain_data(::AbstractVector) = throw(ArgumentError("""
    `data` must be one data set (a Dict, a NamedTuple or a JSON file path) shared by all chains.
    A Vector of data sets, one per chain, is not supported: chains fit to different data
    sample different posteriors, and diagnostics and summaries would pool them as one.
    Run one `stan` call per data set instead, for example in parallel:

        jobs = [stan(model, method; data = d, async = true) for d in datasets]
        fits = fetch.(jobs)"""))

write_input(::Nothing, path) = nothing
write_input(file::AbstractString, path) = (isfile(file) || error("file not found: $file"); file)
function write_input(x::Union{AbstractDict,NamedTuple}, path)
    open(io -> JSON.print(io, stan_json(x)), path, "w")
    path
end

"""
    stan_json(x)

Convert Julia values to the JSON layout CmdStan reads:

* matrices and higher arrays become nested arrays by *row* (`M[i][j]`);
  JSON.jl on its own writes a `Matrix` by columns, which Stan would read
  transposed
* complex numbers become `[re, im]`
* tuples become objects with keys `"1"`, `"2"`, …
* `Bool` becomes `0`/`1`
"""
stan_json(x::Union{AbstractDict,NamedTuple}) =
    Dict{String,Any}(string(k) => stan_json(v) for (k, v) in pairs(x))
stan_json(x::AbstractVector) = [stan_json(v) for v in x]
stan_json(x::AbstractArray) =
    [stan_json(x[i, ntuple(_ -> Colon(), ndims(x) - 1)...]) for i in axes(x, 1)]
stan_json(x::Complex) = [real(x), imag(x)]
stan_json(x::Tuple) = Dict{String,Any}(string(i) => stan_json(v) for (i, v) in enumerate(x))
stan_json(x::Bool) = Int(x)
stan_json(x) = x

"""
`init` → (argument for `cmdline`, init files written). A `Vector` of
Dict/NamedTuple becomes `<base>_init_<i>.json`, one per chain. CmdStan's own
`num_chains` finds those by itself when given `<base>_init.json`.
"""
write_inits(::Nothing, base, n; kw...) = (nothing, String[])
write_inits(x::Real, base, n; kw...) = (x, String[])
function write_inits(x, base, n; kw...)
    f = write_input(x, base * "_init.json")
    (f, [f])
end
function write_inits(x::AbstractVector, base, n; kw...)
    all(i -> i isa Union{AbstractDict,NamedTuple}, x) || throw(ArgumentError(
        "init as a Vector must hold one Dict or NamedTuple per chain"))
    length(x) == n || throw(ArgumentError(
        "init has $(length(x)) entries but there are $n chain(s)"))
    n == 1 && return write_inits(x[1], base, 1)
    files = [write_input(x[i], chain_file(base * "_init.json", i)) for i in 1:n]
    # Fallback CmdStan reads only if a per-chain file is missing.
    cp(files[1], base * "_init.json"; force = true)
    (base * "_init.json", files)
end

chain_file(file, i) = ((root, ext) = splitext(file); "$(root)_$(i)$(ext)")

# With num_chains = N > 1 CmdStan writes `<base>_1.csv … <base>_N.csv`.
output_files(file, n) = n == 1 ? [file] : [chain_file(file, i) for i in 1:n]

check_cmdstan_version(model::StanModel, method::StanMethod) =
    check_cmdstan_version(model.cmdstan_home, max(MIN_CMDSTAN, min_cmdstan_version(method)))
