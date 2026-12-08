using CmdstanJ, Test

const S = CmdstanJ
args(m) = S.method_args(m)

@testset "CmdstanJ" begin

@testset "method arguments (no CmdStan needed)" begin
    @test args(Sample()) == String[]
    @test args(Sample(num_samples = 500, delta = 0.9)) ==
        ["num_samples=500", "adapt", "delta=0.9"]
    @test args(Sample(engine = :static, int_time = 3.0)) ==
        ["algorithm=hmc", "engine=static", "int_time=3.0"]
    @test args(Sample(algorithm = :fixed_param)) == ["algorithm=fixed_param"]
    # max_depth / int_time imply the engine, and follow `engine=` directly
    @test args(Sample(max_depth = 12, metric = :dense_e)) ==
        ["algorithm=hmc", "engine=nuts", "max_depth=12", "metric=dense_e"]
    @test args(Sample(int_time = 1.0)) == ["algorithm=hmc", "engine=static", "int_time=1.0"]
    @test_throws ArgumentError args(Sample(engine = :static, max_depth = 5))
    @test_throws ArgumentError args(Sample(algorithm = :fixed_param, stepsize = 0.1))

    @test args(Optimize(jacobian = true)) == ["jacobian=1"]
    @test args(Optimize(history_size = 7)) == ["algorithm=lbfgs", "history_size=7"]
    @test_throws ArgumentError args(Optimize(algorithm = :newton, tol_obj = 1e-8))

    @test args(Variational(algorithm = :fullrank, adapt_iter = 20)) ==
        ["algorithm=fullrank", "adapt", "iter=20"]
    @test args(Pathfinder(num_paths = 4, psis_resample = false)) ==
        ["num_paths=4", "psis_resample=0"]
    @test args(Laplace(mode = "opt.csv", draws = 100)) == ["mode=opt.csv", "draws=100"]
    @test args(GenerateQuantities(fitted_params = "fit.csv")) == ["fitted_params=fit.csv"]
    @test_throws ArgumentError args(LogProb())
    @test args(Diagnose(epsilon = 1e-6)) == ["test=gradient", "epsilon=1.0e-6"]
end

@testset "cmdline (no CmdStan needed)" begin
    m = StanModel("dummy", "parameters { real x; } model { x ~ normal(0, 1); }";
                  compile = false)
    c = cmdline(m, Sample(num_samples = 10); num_chains = 4, seed = 1,
                data_file = "d.json", output_file = "o.csv",
                output = OutputSettings(sig_figs = 18))
    @test c.exec == [m.exec_path, "method=sample", "num_samples=10", "num_chains=4",
        "id=1", "data", "file=d.json", "random", "seed=1", "output", "file=o.csv",
        "sig_figs=18"]
    @test_throws ArgumentError cmdline(m, Optimize(); num_chains = 4)
end

@testset "model options and data checks (no CmdStan needed)" begin
    m = StanModel("dummy", "parameters { real x; } model { x ~ normal(0, 1); }";
                  compile = false, stanc_options = ["--O1"],
                  cpp_options = Dict(:STAN_THREADS => true), include_paths = ["inc"])
    @test m.cpp_options == Dict("STAN_THREADS" => "true")
    @test S.stanc_flags(m) == ["--O1", "--include-paths=" * abspath("inc")]
    @test_throws ArgumentError StanModel("empty", "  ")
    @test_throws ArgumentError StanModel("not_a_stan_file.txt")
    @test_throws ArgumentError StanModel("/no/such/file.stan")

    @test S.value_dims(3) == 0
    @test S.value_dims([1, 2]) == 1
    @test S.value_dims(zeros(2, 3)) == 2
    @test S.value_dims([[1.0, 2.0], [3.0, 4.0]]) == 2
    @test S.value_dims(Int[]) === nothing
    @test S.all_ints([1, 2]) && !S.all_ints([1.0, 2.0]) && !S.all_ints(true)

    # Fake `stanc --info` so the check runs without CmdStan.
    m.info = Dict{String,Any}("inputs" => Dict{String,Any}(
        "N" => Dict("type" => "int", "dimensions" => 0),
        "y" => Dict("type" => "int", "dimensions" => 1),
        "X" => Dict("type" => "real", "dimensions" => 2)))
    @test check_data(m, (N = 2, y = [0, 1], X = zeros(2, 2), extra = "ok")) === nothing
    @test check_data(m, Dict("N" => 0, "y" => Int[], "X" => [[1.0, 2.0]])) === nothing
    err = try check_data(m, (N = 2.0, y = [[0], [1]])); "" catch e; sprint(showerror, e) end
    @test occursin("`X` is missing", err)
    @test occursin("`N` is declared int", err)
    @test occursin("`y` has 2 dimension(s), the program declares 1", err)
    @test_throws ArgumentError check_data(m, nothing)

    @test S.min_cmdstan_version(Laplace(mode = "opt.csv")) == v"2.32.0"
    @test S.min_cmdstan_version(Pathfinder()) == v"2.33.0"
    @test S.min_cmdstan_version(Sample()) == v"2.28.0"
end

home = try cmdstan_home() catch; "" end
if isempty(home) || !isdir(home)
    @info "CmdStan not found: skipping end-to-end tests"
else
@testset "end-to-end, all methods on one model (CmdStan $(cmdstan_version()))" begin
    src = """
    data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
    parameters { real<lower=0,upper=1> theta; }
    model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
    generated quantities { int y_rep = bernoulli_rng(theta); }
    """
    data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])
    m = StanModel("bernoulli", src)

    fit = stan(m, Sample(num_samples = 200); data, num_chains = 2, seed = 42)
    @test success(fit) && all(isfile, fit.output_files)

    opt = stan(m, Optimize(jacobian = true); data)
    @test success(opt)

    for meth in (Variational(), Pathfinder(), Diagnose(),
                 Laplace(mode = opt.output_files[1], draws = 100),
                 GenerateQuantities(fitted_params = fit.output_files[1]))
        r = stan(m, meth; data, seed = 1)
        @test success(r)
    end

    params = joinpath(m.tmpdir, "theta.json")
    write(params, "{\"theta\": 0.3}")
    @test success(stan(m, LogProb(constrained_params = params); data))

    # Data checked before CmdStan runs
    @test model_info(m)["parameters"]["theta"]["dimensions"] == 0
    @test_throws ArgumentError stan(m, Sample(); data = (N = 10,))
    @test_throws ArgumentError stan(m, Sample(); data = (N = 2, y = [0.0, 1.0]))
end

@testset "compilation: files, includes, cache, errors" begin
    # A program that has never been built, so the first build is a cache miss.
    tag = string(rand(UInt64); base = 16)
    dir = mktempdir()
    write(joinpath(dir, "prior.stanfunctions"),
          "real my_prior_lpdf(real x) { return normal_lpdf(x | 0, 1); }\n")
    file = joinpath(dir, "inc_model.stan")
    write(file, """
    // $tag
    functions { #include prior.stanfunctions }
    parameters { real mu; }
    model { mu ~ my_prior(); }
    """)

    m1 = StanModel(file)
    @test m1.name == "inc_model" && isfile(m1.exec_path)
    @test dirname(file) in m1.include_paths
    @test any(endswith("prior.stanfunctions"), model_info(m1)["included_files"])
    @test isfile(S.cached_exec_path(m1))
    @test success(stan(m1, Sample(num_samples = 50); seed = 1))

    # Same program in a new tmpdir: copied from the cache, no C++ build.
    t = @elapsed m2 = StanModel(file)
    @test m2.tmpdir != m1.tmpdir && isfile(m2.exec_path)
    @test t < 5

    # Changing an included file changes the cache key.
    k1 = S.cache_key(m1)
    write(joinpath(dir, "prior.stanfunctions"),
          "real my_prior_lpdf(real x) { return normal_lpdf(x | 0, 2); }\n")
    @test S.cache_key(m1) != k1
    m1.stanc_options = ["--O0"]
    @test S.cache_key(m1) != k1

    # stanc errors are reported without starting the C++ build.
    err = try StanModel("bad", "parameters { real x } model { }"); "" catch e; e end
    @test err isa StanModelError && occursin("Syntax error", err.message)
end

@testset "running: run ids, chains, inits, logs, async, errors" begin
    m = StanModel("bern2", """
    data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
    parameters { real<lower=0,upper=1> theta; }
    model { y ~ bernoulli(theta); }
    """)
    data = (N = 4, y = [0, 1, 0, 1])
    # One draw with a tiny step and no warmup stays at the init.
    still = Sample(num_warmup = 0, num_samples = 1, adapt_engaged = false, stepsize = 1e-9)
    draw(f) = parse(Float64, split(last(filter(!startswith("#"), readlines(f))), ",")[end])

    # Unique files per run
    r1 = stan(m, still; data)
    r2 = stan(m, still; data)
    @test (r1.run_id, r2.run_id) == (1, 2)
    @test isdisjoint(r1.output_files, r2.output_files) && all(isfile, r1.output_files)

    for ch in (:cmdstan, :processes)
        r = stan(m, still; data, num_chains = 2, chains = ch,
                 init = [(theta = 0.1,), (theta = 0.9,)])
        @test r.chains == ch
        @test draw.(r.output_files) ≈ [0.1, 0.9] atol = 1e-4
        @test length(r.log_files) == (ch == :processes ? 2 : 1)
        @test all(isfile, r.log_files) && length(r.init_files) == 2
        @test length(r.returncodes) == length(r.cmds) == length(r.log_files)
    end
    # No leftover placeholder log for :processes
    rp = stan(m, still; data, num_chains = 2, chains = :processes)
    @test !isfile(joinpath(m.tmpdir, "bern2_sample_run$(rp.run_id).log"))

    @test_throws ArgumentError stan(m, still; data, num_chains = 2, init = [(theta = 0.5,)])
    @test_throws ArgumentError stan(m, still; data, chains = :threads)

    # Logging to the terminal and the log file
    out = mktemp() do path, io
        redirect_stdout(io) do
            stan(m, still; data, num_chains = 2, chains = :processes, show_logging = true)
        end
        flush(io); read(path, String)
    end
    @test occursin("chain 1: method = sample", out) && occursin("chain 2: id = 2", out)

    # Errors carry CmdStan's message; throw_on_error = false returns the result.
    err = try stan(m, still; data, init = (theta = 5.0,)); nothing catch e; e end
    @test err isa StanRunError && occursin("Initialization failed", sprint(showerror, err))
    @test !success(err.result)
    r = stan(m, still; data, init = (theta = 5.0,), throw_on_error = false)
    @test !success(r) && r.returncodes != [0]

    # Async and cancellation
    job = stan(m, Sample(num_samples = 100); data, async = true)
    @test job isa StanRun
    @test success(fetch(job))
    job = stan(m, Sample(num_samples = 10^8); data, async = true)
    sleep(0.5)
    kill(job)
    err = try fetch(job); nothing catch e; e end
    @test err isa StanRunError && err.result.cancelled
    @test istaskdone(job)
end
end

end
