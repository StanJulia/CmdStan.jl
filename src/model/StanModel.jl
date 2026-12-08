"""
Error thrown when a Stan program fails to compile.
"""
struct StanModelError <: Exception
    name::String
    message::String
end

Base.showerror(io::IO, e::StanModelError) =
    print(io, "StanModelError: compiling model `", e.name, "` failed:\n", e.message)

"""
    StanModel(name, source; tmpdir = mktempdir(), compile = true)

A Stan program, compiled once and usable with every CmdStan method.

Unlike the v10 packages (`SampleModel`, `OptimizeModel`, ...), the model holds
*no* method settings. Those live in the method objects passed to [`stan`](@ref).
"""
mutable struct StanModel
    name::String
    source::String
    tmpdir::String
    exec_path::String
    cmdstan_home::String
end

function StanModel(name::AbstractString, source::AbstractString;
        tmpdir::AbstractString = mktempdir(), compile::Bool = true)
    isdir(tmpdir) || mkpath(tmpdir)
    base = joinpath(tmpdir, name)
    exec_path = Sys.iswindows() ? base * ".exe" : base
    m = StanModel(name, strip(source), tmpdir, exec_path, "")
    compile && compile!(m)
    m
end

stan_file(m::StanModel) = joinpath(m.tmpdir, m.name * ".stan")
output_base(m::StanModel) = joinpath(m.tmpdir, m.name)

"""
    compile!(m::StanModel; force = false)

Write the `.stan` file and build the executable with CmdStan's makefile.
Skips the build when the executable is newer than the source, unless `force`.

TODO (plan phase 1): stanc/C++ flags, `STAN_THREADS`, include paths, reuse of a
cached executable keyed on the source hash.
"""
function compile!(m::StanModel; force::Bool = false)
    home = cmdstan_home()
    m.cmdstan_home = home
    file = stan_file(m)
    if !isfile(file) || read(file, String) != m.source
        write(file, m.source)
    end
    if !force && isfile(m.exec_path) && mtime(m.exec_path) >= mtime(file)
        return m
    end
    err = IOBuffer()
    ok = success(pipeline(
        `$(make_command()) -C $home $(m.exec_path)`; stdout = devnull, stderr = err))
    ok || throw(StanModelError(m.name, String(take!(err))))
    m
end

function Base.show(io::IO, m::StanModel)
    print(io, "StanModel(\"", m.name, "\", ", isfile(m.exec_path) ? "compiled" : "not compiled", ")")
end
