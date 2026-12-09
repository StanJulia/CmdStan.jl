"""
    cmdline(model, method; id=1, data_file=nothing, init=nothing, seed=nothing,
            output_file, output=OutputSettings(), num_chains=nothing,
            num_threads=nothing) -> Cmd

Build the full CmdStan command for one process:

    <exe> method=<name> <method args> [num_chains=N] id=… data file=… init=…
          random seed=… output file=… … num_threads=…

Pure (no I/O), so it is unit-tested without CmdStan.
"""
function cmdline(model::StanModel, method::StanMethod;
        id::Int = 1,
        data_file::Union{Nothing,AbstractString} = nothing,
        init::Union{Nothing,AbstractString,Real} = nothing,
        seed::Union{Nothing,Integer} = nothing,
        output_file::AbstractString = output_base(model) * "_output.csv",
        diagnostic_file::Union{Nothing,AbstractString} = nothing,
        profile_file::Union{Nothing,AbstractString} = nothing,
        output::OutputSettings = OutputSettings(),
        num_chains::Union{Nothing,Int} = nothing,
        num_threads::Union{Nothing,Int} = nothing)

    args = ["method=$(method_name(method))"; method_args(method)]
    if num_chains !== nothing && num_chains != 1
        supports_chains(method) ||
            throw(ArgumentError("num_chains is not supported by method=$(method_name(method))"))
        push!(args, "num_chains=$num_chains")
    end
    push!(args, "id=$id")
    data_file === nothing || append!(args, ["data", "file=$data_file"])
    append!(args, kv(:init, init))
    seed === nothing || append!(args, ["random", "seed=$seed"])
    append!(args, ["output", "file=$output_file"])
    append!(args, kv(:diagnostic_file, diagnostic_file))
    append!(args, kv(:profile_file, profile_file))
    append!(args, kvs(output, :refresh, :sig_figs, :save_cmdstan_config))
    append!(args, kv(:num_threads, num_threads))
    cmdstan_cmd(`$(model.exec_path) $args`, model.cmdstan_home)
end
