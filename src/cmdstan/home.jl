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
    cmdstan_version(home = cmdstan_home()) -> Union{VersionNumber, Nothing}

CmdStan version, read from its makefile. Used to gate method/argument support
(e.g. `laplace` needs ≥ 2.32, `pathfinder` ≥ 2.33).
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

make_command() = Sys.iswindows() ? "mingw32-make" : "make"
