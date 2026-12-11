const _CMDSTAN_HOME = Ref{String}("")

"""
    cmdstan_home() -> String

Directory of the CmdStan installation. Taken from, in order:
`set_cmdstan_home!`, `ENV["CMDSTAN"]`, `ENV["JULIA_CMDSTAN_HOME"]`,
`ENV["CMDSTAN_HOME"]`. Throws if none is set.
"""
function cmdstan_home()
    isempty(_CMDSTAN_HOME[]) || return _CMDSTAN_HOME[]
    for key in ("CMDSTAN", "JULIA_CMDSTAN_HOME", "CMDSTAN_HOME")
        haskey(ENV, key) && return ENV[key]
    end
    error("CmdStan location unknown: set ENV[\"CMDSTAN\"] or call set_cmdstan_home!(path).")
end

"""
    set_cmdstan_home!(path)

Override the CmdStan location for this Julia session.
"""
set_cmdstan_home!(path::AbstractString) = (_CMDSTAN_HOME[] = String(path))

"""
    MIN_CMDSTAN

The oldest CmdStan that CmdStan.jl supports (and is tested with): 2.40.

Older versions lack features CmdStan.jl relies on, e.g. per-chain file lists for
`generate_quantities` (2.37), rank-normalized ESS and R̂ in `stansummary`
(2.36) and correct unconstrained `log_prob` input (2.39).
"""
const MIN_CMDSTAN = v"2.40.0"

"""
    cmdstan_version(home = cmdstan_home()) -> Union{VersionNumber, Nothing}

CmdStan version, read from its makefile (`nothing` if it can't be found).
"""
function cmdstan_version(home::AbstractString = cmdstan_home())
    mk = joinpath(home, "makefile")
    isfile(mk) || return nothing
    for line in eachline(mk)
        m = match(r"^CMDSTAN_VERSION\s*:=\s*([0-9.]+)", line)
        m === nothing || return VersionNumber(m[1])
    end
    nothing
end

"""
    check_cmdstan_version(home = cmdstan_home(), need = MIN_CMDSTAN)

Throw an `ErrorException` if the CmdStan at `home` is older than `need`.
"""
function check_cmdstan_version(home::AbstractString = cmdstan_home(), need::VersionNumber = MIN_CMDSTAN)
    v = cmdstan_version(home)
    v === nothing || v >= need || error(
        "CmdStan.jl needs CmdStan ≥ $need, but $home is CmdStan $v. Install a newer " *
        "release (https://github.com/stan-dev/cmdstan/releases) and point to it with " *
        "ENV[\"CMDSTAN\"] or set_cmdstan_home!(path).")
    nothing
end

make_command() = Sys.iswindows() ? "mingw32-make" : "make"

"""
    cmdstan_cmd(cmd::Cmd, home; windows = Sys.iswindows(), gxx = Sys.which("g++"),
                bindir = Sys.BINDIR, path = get(ENV, "PATH", "")) -> Cmd

`cmd` (a model executable or one of CmdStan's tools) with a `PATH` under which
it loads the right DLLs. Elsewhere than on Windows `cmd` is returned unchanged.

On Windows the programs load `libwinpthread-1.dll` from the MinGW toolchain
that built them, and `tbb.dll` from CmdStan. Julia's own `bin` folder, which
comes first on `PATH` in Julia's environment, has another
`libwinpthread-1.dll`: started from Julia with that one, a model waits forever
(found on GitHub's Windows runners; from a shell it runs). So the folder of
the `g++` that builds the models goes first, then CmdStan's TBB folder (as
CmdStan's build asks), and Julia's `bin` folder is left out.
"""
function cmdstan_cmd(cmd::Cmd, home::AbstractString; windows::Bool = Sys.iswindows(),
        gxx = Sys.which("g++"), bindir::AbstractString = Sys.BINDIR,
        path::AbstractString = get(ENV, "PATH", ""))
    windows || return cmd
    isempty(home) && (home = cmdstan_home())
    key(d) = lowercase(rstrip(normpath(d), ['\\', '/']))
    front = String[]
    gxx === nothing || push!(front, dirname(gxx))
    push!(front, joinpath(home, "stan", "lib", "stan_math", "lib", "tbb"))
    rest = filter(d -> !isempty(d) && key(d) != key(bindir) && !(key(d) in key.(front)),
                  split(path, ';'))
    addenv(cmd, "PATH" => join(vcat(front, rest), ';'))
end
