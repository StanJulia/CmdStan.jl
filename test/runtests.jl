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
end
end

end
