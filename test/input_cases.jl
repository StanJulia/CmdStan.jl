# Input cases from Stan.jl v10's Examples-Test-Cases: the ways data and inits
# can be given. Included from runtests.jl when CmdStan is available.

@testset "input cases from Stan.jl v10" begin
    bern = StanModel("bern_inputs", """
    data { int<lower=1> N; array[N] int<lower=0,upper=1> y; }
    parameters { real<lower=0,upper=1> theta; }
    model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
    """)
    y = [0, 1, 0, 1, 0, 0, 0, 0, 0, 1]
    theta_mean(r) = sum(stan_variable(r, :theta)) / length(stan_variable(r, :theta))
    # One draw with a tiny step and no warmup stays at the init.
    still = Sample(num_warmup = 0, num_samples = 1, adapt_engaged = false, stepsize = 1e-9)
    first_theta(r) = [stan_variable(r, :theta)[i] for i in 1:length(r.output_files)]

    @testset "data: Dict with String or Symbol keys, NamedTuple" begin
        for data in (Dict("N" => 10, "y" => y), Dict(:N => 10, :y => y), (N = 10, y = y))
            r = stan(bern; data, seed = 1)
            @test theta_mean(r) ≈ 0.33 rtol = 0.2
        end
        # Same draws whatever the container
        a = stan(bern; data = Dict("N" => 10, "y" => y), seed = 3)
        b = stan(bern; data = (N = 10, y = y), seed = 3)
        @test stan_variable(a, :theta) == stan_variable(b, :theta)
    end

    @testset "data and inits from JSON files (InitThetaFile)" begin
        dir = mktempdir()
        datafile = joinpath(dir, "bernoulli.data.json")
        initfile = joinpath(dir, "bernoulli.init.json")
        write(datafile, """{"N": 10, "y": [0, 1, 0, 1, 0, 0, 0, 0, 0, 1]}""")
        write(initfile, """{"theta": 0.6}""")
        r = stan(bern; data = datafile, init = initfile, num_chains = 4)
        @test theta_mean(r) ≈ 0.33 rtol = 0.2
        @test r.data_file == datafile
        @test first_theta(stan(bern, still; data = datafile, init = initfile)) ≈ fill(0.6, 4) atol = 1e-4
        @test_throws Exception stan(bern; data = joinpath(dir, "missing.json"))
    end

    @testset "inits: Dict, Vector of Dicts (InitThetaDict, InitThetaDictArray)" begin
        data = (N = 10, y = y)
        r = stan(bern, still; data, init = Dict("theta" => 0.6))
        @test first_theta(r) ≈ fill(0.6, 4) atol = 1e-4       # every chain
        inits = [Dict("theta" => 0.6), Dict("theta" => 0.4), Dict("theta" => 0.2), Dict("theta" => 0.1)]
        r = stan(bern, still; data, init = inits, num_chains = 4)
        @test first_theta(r) ≈ [0.6, 0.4, 0.2, 0.1] atol = 1e-4
        r = stan(bern; data, init = inits, num_chains = 4)
        @test theta_mean(r) ≈ 0.33 rtol = 0.2
    end

    @testset "one data set per chain is rejected (MatrixInput/input_array)" begin
        datasets = [(N = 10, y = y), (N = 4, y = [1, 1, 0, 1])]
        err = try stan(bern; data = datasets, num_chains = 2); nothing catch e; e end
        @test err isa ArgumentError
        @test occursin("one `stan` call per data set", sprint(showerror, err))
        # Also without the data check, and with one process per chain.
        @test_throws ArgumentError stan(bern; data = datasets, num_chains = 2,
                                        chains = :processes, check_data = false)
        # The suggested replacement works.
        fits = fetch.([stan(bern; data = d, async = true) for d in datasets])
        @test all(success, fits) && length(fits) == 2
    end

    @testset "one observation (ScalarObs)" begin
        r = stan(bern; data = Dict("N" => 1, "y" => [0]), num_chains = 4)
        @test theta_mean(r) ≈ 1 / 3 rtol = 0.2            # Beta(1, 2)
    end

    @testset "zero-length array (ZeroLengthArray)" begin
        m = StanModel("zero_length", """
        data { int<lower=1> N; array[N] int<lower=0,upper=1> y; array[0] real empty; }
        parameters { real<lower=0,upper=1> theta; }
        model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
        """)
        r = stan(m; data = Dict("N" => 10, "y" => y, "empty" => Float64[]))
        @test theta_mean(r) ≈ 0.33 atol = 0.2
    end

    @testset "matrix data (MatrixInput)" begin
        m = StanModel("chris", """
        data { int n_rows; int<lower=1> n_cols; matrix<lower=0>[n_rows,n_cols] x; }
        parameters { real mu; }
        model { mu ~ normal(0, 1); }
        """)
        x = rand(10, 2)
        for data in (Dict("x" => x, "n_rows" => 10, "n_cols" => 2),
                     Dict(:x => x, :n_rows => 10, :n_cols => 2),
                     (x = x, n_rows = 10, n_cols = 2),
                     (x = fill(0, 10, 2), n_rows = 10, n_cols = 2))   # Int matrix
            r = stan(m; data, seed = 65445)
            @test abs(sum(stan_variable(r, :mu)) / 1000) < 0.3
        end
    end

    @testset "cholesky_factor_cov data and parameters (Cholesky-factor-cov)" begin
        m = StanModel("cholesky_cov", """
        data { int<lower=1> N; real<lower=N-1> nu; cholesky_factor_cov[N] L_Psi; }
        parameters { cholesky_factor_cov[N] L_X; }
        model { L_X ~ inv_wishart_cholesky(nu, L_Psi); }
        """)
        L_Psi = [1.0 0.0 0.0; 2.0 3.0 0.0; 4.0 5.0 6.0]
        r = stan(m; data = (N = 3, nu = 13, L_Psi = L_Psi), num_chains = 2)
        L = stan_variable(r, :L_X)
        @test size(L) == (2000, 3, 3)
        # Lower triangular, positive diagonal: the CSV's column-major order was kept.
        @test all(L[:, 1, 2] .== 0) && all(L[:, 1, 3] .== 0) && all(L[:, 2, 3] .== 0)
        @test all(L[:, 1, 1] .> 0) && all(L[:, 3, 3] .> 0)
        ndf = DataFrame(r; nested = true)
        @test ndf.L_X[1] == L[1, :, :]
    end
end
