pragma Singleton
import QtQml

// the cover sheet's text, where ^{} and _{} raise and lower (^x and _x one character), [top, bottom]
// is a fraction and {m: rows} a matrix; tst_app uirender recomputes the figure each check shows
QtObject {
    id: sheetData

    readonly property int mathSize: 17
    readonly property int scriptSize: 15
    readonly property int noteSize: 14
    readonly property int titleSize: 13
    readonly property int headSize: 12

    // one- and two-letter runs are variables and turn italic, except these words and names
    readonly property var upright: ["ln", "tr", "if", "or", "in", "to", "of", "on", "at", "by", "is", "as", "an",
        "no", "bp", "SE", "ES", "AR", "MA", "IR", "IC", "SR", "TP", "FP", "FN", "VR"]

    function italic(c) {
        if (c === "h") return "\u210E"   // the italic h sits among the letterlike symbols
        const code = c.charCodeAt(0)
        if (code >= 0x61 && code <= 0x7A) return String.fromCodePoint(0x1D44E + code - 0x61)
        if (code >= 0x41 && code <= 0x5A) return String.fromCodePoint(0x1D434 + code - 0x41)
        if (code >= 0x3B1 && code <= 0x3C9) return String.fromCodePoint(0x1D6FC + code - 0x3B1)
        return c
    }

    function markup(text) {
        // scripts become placeholders first, so the italics and escaping below leave them whole
        let s = text.replace(/([\^_])(?:\{([^{}]*)\}|(.))/g, (all, op, group, one) =>
            (op === "^" ? "\u0001" : "\u0003") + (group === undefined ? one : group) + (op === "^" ? "\u0002" : "\u0004"))
        s = s.replace(/[A-Za-zÀ-ÿ]+(?!\u0302)/g, word => word.length > 2 || sheetData.upright.includes(word)
                      ? word : Array.from(word, c => sheetData.italic(c)).join(""))
             .replace(/[α-ω](?!\u0302)/g, c => sheetData.italic(c))
        // maths italics drop combining marks; bars become overlines, hats use the text italic
        s = s.replace(/(\uD835[\uDC00-\uDFFF]|[^\u0304])\u0304/g, "\u0005$1\u0006")
             .replace(/([A-Za-zα-ω]\u0302)/g, "\u000E$1\u000F")
             .replace(/ /g, "\u00A0")   // rich text would drop the spaces at either end
        s = s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        return s.replace(/\u0001/g, "<sup>").replace(/\u0002/g, "</sup>")
                .replace(/\u0003/g, "<sub>").replace(/\u0004/g, "</sub>")
                .replace(/\u0005/g, "<span style=\"text-decoration: overline\">").replace(/\u0006/g, "</span>")
                .replace(/\u000E/g, "<span style=\"font-family: " + Theme.serifFamily + "; font-style: italic\">")
                .replace(/\u000F/g, "</span>")
    }

    readonly property var tabs: [
        {
            title: "Probability",
            blocks: [
                {
                    title: "Distributions",
                    wide: true,
                    head: ["Distribution", "Models", "PMF or PDF", "Mean", "Variance", "MGF"],
                    prose: [1],
                    rows: [
                        ["Bernoulli(p)", "one trial that succeeds with probability p", "p^{k}(1 − p)^{1−k},  k = 0, 1",
                         "p", "p(1 − p)", "1 − p + pe^{t}"],
                        ["Binomial(n, p)", "successes in n independent trials",
                         [{m: [["n"], ["k"]]}, " p^{k}(1 − p)^{n−k}"], "np", "np(1 − p)", "(1 − p + pe^{t})^{n}"],
                        ["Geometric(p)", "trials up to the first success", "(1 − p)^{k−1}p,  k ≥ 1",
                         [["1", "p"]], [["1 − p", "p²"]], [["pe^{t}", "1 − (1 − p)e^{t}"]]],
                        ["Neg. binomial(r, p)", "trials up to the r-th success",
                         [{m: [["k − 1"], ["r − 1"]]}, " p^{r}(1 − p)^{k−r}"], [["r", "p"]], [["r(1 − p)", "p²"]],
                         "(pe^{t}/(1 − (1 − p)e^{t}))^{r}"],
                        ["Poisson(λ)", "count of rare events at rate λ", [["e^{−λ}λ^{k}", "k!"]], "λ", "λ",
                         "exp(λ(e^{t} − 1))"],
                        ["Uniform(a, b)", "equally likely anywhere in [a, b]", [["1", "b − a"]], [["a + b", "2"]],
                         [["(b − a)²", "12"]], [["e^{tb} − e^{ta}", "t(b − a)"]]],
                        ["Exponential(λ)", "waiting time at rate λ; memoryless", "λe^{−λx},  x ≥ 0", [["1", "λ"]],
                         [["1", "λ²"]], [["λ", "λ − t"]]],
                        ["Gamma(k, λ)", "sum of k independent exponential waits",
                         [["λ^{k}x^{k−1}e^{−λx}", "Γ(k)"]], [["k", "λ"]], [["k", "λ²"]], "(λ/(λ − t))^{k}"],
                        ["Normal(μ, σ²)", "sums of many small independent effects",
                         [["1", "σ√(2π)"], " e^{−(x−μ)²/(2σ²)}"], "μ", "σ²", "exp(μt + ½σ²t²)"],
                        ["Lognormal(μ, σ²)", "the exponential of a normal: prices, sizes",
                         [["1", "xσ√(2π)"], " e^{−(ln x−μ)²/(2σ²)}"], "e^{μ+σ²/2}", "(e^{σ²} − 1)e^{2μ+σ²}",
                         "none; E[X^{n}] = e^{nμ+n²σ²/2}"],
                        ["Beta(a, b)", "a probability with a prior; uniform order statistics",
                         [["x^{a−1}(1 − x)^{b−1}", "B(a, b)"]], [["a", "a + b"]], [["ab", "(a + b)²(a + b + 1)"]],
                         "no closed form"]
                    ]
                },
                {
                    title: "Rules",
                    items: [
                        { math: ["P(A | B) = ", ["P(B | A) P(A)", "P(B)"]], note: "Bayes: update the prior P(A) on evidence B" },
                        { math: "P(B) = ∑_{i} P(B | A_{i}) P(A_{i})", note: "total probability over a partition of the outcomes" },
                        { math: "P(A ∪ B) = P(A) + P(B) − P(A ∩ B)", note: "inclusion–exclusion; signs alternate for more sets" },
                        { math: "E[g(X)] = ∑_{x} g(x) P(X = x)", note: "no need for the law of g(X); ∫ g(x) f(x) dx with a density" },
                        { math: "E[X] = E[E[X | Y]]", note: "tower law: condition on whatever makes it easy" },
                        { math: "Var(X) = E[Var(X | Y)] + Var(E[X | Y])", note: "total variance: within groups plus between groups" },
                        { math: "Var(X) = E[X²] − (E[X])²", note: "and Var(aX + b) = a² Var(X)" },
                        { math: "Cov(X, Y) = E[XY] − E[X] E[Y]", note: "independence gives 0, but 0 does not give independence" },
                        { math: "Var(∑ X_{i}) = ∑ Var(X_{i}) + 2 ∑_{i<j} Cov(X_{i}, X_{j})", note: "with weights w it is w⊤Σw" },
                        { math: "E[X] = ∑_{k≥1} P(X ≥ k)", note: "tail sum for X = 0, 1, 2, …; ∫ P(X > x) dx when continuous" },
                        { math: "P(X > s + t | X > s) = P(X > t)", note: "memoryless: only the exponential and the geometric" }
                    ]
                },
                {
                    title: "Bounds and limits",
                    items: [
                        { math: ["P(X ≥ a) ≤ ", ["E[X]", "a"]], note: "Markov, for X ≥ 0" },
                        { math: ["P(|X − μ| ≥ kσ) ≤ ", ["1", "k²"]], note: "Chebyshev" },
                        { math: "E[f(X)] ≥ f(E[X])", note: "Jensen, for convex f" },
                        { math: "|E[XY]| ≤ √(E[X²] E[Y²])", note: "Cauchy–Schwarz; so a correlation lies in [−1, 1]" },
                        { math: "P(X ≥ a) ≤ e^{−ta} E[e^{tX}]", note: "Chernoff: holds for every t > 0, so take the best" },
                        { math: "X̄_{n} → μ", note: "law of large numbers: the sample mean settles at μ" },
                        { math: ["√n ", ["X̄_{n} − μ", "σ"], " → N(0, 1)"], note: "central limit theorem: the mean of n draws has sd σ/√n" }
                    ]
                },
                {
                    title: "Sums and extremes",
                    items: [
                        { math: "Poisson(λ_{1}) + Poisson(λ_{2}) = Poisson(λ_{1} + λ_{2})", note: "independent counts add" },
                        { math: "N(μ_{1}, σ_{1}²) + N(μ_{2}, σ_{2}²) = N(μ_{1} + μ_{2}, σ_{1}² + σ_{2}²)",
                          note: "independent normals add; n Bernoullis make a binomial, k exponentials a gamma" },
                        { math: "min(X_{1}, …, X_{n}) ∼ Exponential(λ_{1} + … + λ_{n})",
                          note: "competing exponentials: each comes first with probability its λ over the total" },
                        { math: "P(max ≤ x) = F(x)^{n},  P(min > x) = (1 − F(x))^{n}", note: "n independent draws from F" },
                        { math: ["E[U_{(k)}] = ", ["k", "n + 1"]], note: "k-th smallest of n uniforms, which is Beta(k, n − k + 1)" },
                        { math: "F^{−1}(U) ∼ F", note: "inverse transform sampling from a uniform U; and F(X) is uniform" },
                        { math: "X | Y = y ∼ N(μ_{X} + ρ(σ_{X}/σ_{Y})(y − μ_{Y}), (1 − ρ²)σ_{X}²)",
                          note: "bivariate normal: regression to the mean" },
                        { math: "1 − ∏_{k<n}(1 − k/365) ≈ 1 − e^{−n(n−1)/730}",
                          note: "birthday problem: a shared birthday among n people; n = 23 gives 0.507",
                          checks: [{ fn: "birthday", args: [23], shows: "n = 23 gives 0.507" }] }
                    ]
                }
            ]
        },
        {
            title: "Puzzles",
            blocks: [
                {
                    title: "Expectation tricks",
                    items: [
                        { math: "E[X_{1} + … + X_{n}] = E[X_{1}] + … + E[X_{n}]", note: "linearity, even when the X are dependent" },
                        { math: "E[count] = ∑ P(A_{i})", note: "count with indicators: a random permutation has 1 fixed point on average" },
                        { math: "E[T] = n(1 + ½ + … + 1/n)", note: "coupon collector: seeing all 6 faces of a die takes 14.7 rolls",
                          checks: [{ fn: "coupon", args: [6], shows: "14.7 rolls" }] },
                        { math: "1 + ½ + … + 1/n ≈ ln n + 0.5772", note: "harmonic numbers; also the expected records among n draws" },
                        { math: ["E[piece] = ", ["1", "n + 1"]], note: "n uniform cuts: every piece of the stick has the same mean" },
                        { math: ["E[first special] = ", ["n + 1", "r + 1"]],
                          note: "draws without replacement, r special among n: the first ace comes at 10.6",
                          checks: [{ fn: "firstSpecial", args: [52, 4], shows: "10.6" }] }
                    ]
                },
                {
                    title: "Stopping and martingales",
                    items: [
                        { math: "m_{i} = 1 + ∑_{j} P_{ij} m_{j}", note: "first-step analysis: expected steps to the goal, where m = 0" },
                        { math: "E[T] = ∑ 2^{k}",
                          note: "fair-coin flips to see a pattern, over each k where its first k letters match its last k: HH 6, HT 4, HHH 14, HTH 10",
                          checks: [{ fn: "pattern", args: ["HH"], shows: "HH 6" }, { fn: "pattern", args: ["HT"], shows: "HT 4" },
                                   { fn: "pattern", args: ["HHH"], shows: "HHH 14" }, { fn: "pattern", args: ["HTH"], shows: "HTH 10" }] },
                        { math: "E[S_{T}] = E[T] E[X]", note: "Wald: S sums iid steps X up to a stopping time T" },
                        { math: "E[M_{T}] = M_{0}", note: "optional stopping for a martingale M, when T is bounded (or the steps are and E[T] < ∞)" },
                        { math: ["P(reach N before 0) = ", ["i", "N"]], note: "gambler’s ruin from i in a fair game; it lasts i(N − i) steps on average" },
                        { math: ["P(reach N before 0) = ", ["1 − (q/p)^{i}", "1 − (q/p)^{N}"]],
                          note: "biased game: up with probability p, down with q = 1 − p" }
                    ]
                },
                {
                    title: "Markov chains",
                    items: [
                        { math: "P(X_{n+1} = j | X_{n} = i) = P_{ij}", note: "transition matrix; n steps take Pⁿ" },
                        { math: "πP = π,  ∑ π_{i} = 1", note: "stationary distribution: the long-run share of time in each state" },
                        { math: ["E_{i}[return time] = ", ["1", "π_{i}"]], note: "mean time to come back to i" },
                        { math: "π_{i}P_{ij} = π_{j}P_{ji}", note: "detailed balance makes π stationary; a walk on a graph has π ∝ degree" },
                        { math: "h_{i} = ∑_{j} P_{ij}h_{j},  h = 1 on A, 0 on B", note: "absorption: the chance of reaching A before B" },
                        { math: [{m: [["1 − a", "a"], ["b", "1 − b"]]}, "  ⇒  π = ", ["(b, a)", "a + b"]],
                          note: "two states: leave the first with probability a, the second with b" }
                    ]
                },
                {
                    title: "Classic results",
                    items: [
                        { math: "E[X_{1} / ∑ X_{i}] = 1/n", note: "symmetry: exchangeable variables split everything evenly" },
                        { math: ["P(A always ahead) = ", ["a − b", "a + b"]], note: "ballot problem: a votes against b, counted in random order" },
                        { math: "P(best) → 1/e ≈ 0.368", note: "secretary problem: let n/e go by, then take the first that beats them all",
                          checks: [{ fn: "exp", args: [-1], shows: "0.368" }] },
                        { math: "v_{k+1} = E[max(X, v_{k})],  v_{0} = 3.5",
                          note: "a die with k rerolls: keep a roll above what rerolling is worth; 4.25 with one, 4.67 with two",
                          checks: [{ fn: "reroll", args: [1], shows: "4.25" }, { fn: "reroll", args: [2], shows: "4.67" }] },
                        { math: "P(no fixed point) → 1/e", note: "derangements of a random permutation" },
                        { math: "P(triangle) = 1/4", note: "two uniform cuts of a stick make a triangle" },
                        { math: "P(switch wins) = 2/3", note: "Monty Hall: the host’s choice carries information" },
                        { math: "red share → Uniform(0, 1)", note: "Pólya urn from one red and one blue ball: a martingale" },
                        { math: "P(return to 0) = 1 (d ≤ 2),  0.34 (d = 3)", note: "simple random walks are recurrent only up to the plane" }
                    ]
                }
            ]
        },
        {
            title: "Stochastic & options",
            blocks: [
                {
                    title: "Brownian motion and Itô",
                    items: [
                        { math: "W_{t} − W_{s} ∼ N(0, t − s)", note: "independent increments from W₀ = 0" },
                        { math: "W_{t},  W_{t}² − t,  e^{θW − θ²t/2}", note: "martingales" },
                        { math: "(dW)² = dt,  dW dt = (dt)² = 0", note: "the multiplication rules behind Itô" },
                        { math: "df = (f_{t} + μf_{x} + ½σ²f_{xx})dt + σf_{x} dW", note: "Itô’s lemma for dX = μ dt + σ dW" },
                        { math: "d(XY) = X dY + Y dX + dX dY", note: "product rule with its Itô term" },
                        { math: "E[(∫ H dW)²] = E[∫ H² dt]", note: "Itô isometry; the integral itself has mean 0" },
                        { math: "P(max_{s≤t} W_{s} ≥ a) = 2P(W_{t} ≥ a)", note: "reflection principle, a > 0" },
                        { math: ["P(hit b before −a) = ", ["a", "a + b"]], note: "from 0; the exit takes ab on average" }
                    ]
                },
                {
                    title: "Models",
                    items: [
                        { math: "dS = μS dt + σS dW", note: "geometric Brownian motion" },
                        { math: "S_{t} = S_{0} exp((μ − ½σ²)t + σW_{t})", note: "log returns are normal; the mean grows at μ, the median at μ − ½σ²" },
                        { math: "dX = θ(μ − X)dt + σ dW", note: "Ornstein–Uhlenbeck: pulled to μ at rate θ; half-life ln 2/θ" },
                        { math: "X_{t} ∼ N(μ + (X_{0} − μ)e^{−θt},  σ²(1 − e^{−2θt})/2θ)", note: "its law; the long-run variance is σ²/2θ" },
                        { math: "dW^{Q} = dW + θ dt", note: "Girsanov: a new measure shifts the drift and keeps σ; for stocks θ = (μ − r)/σ" },
                        { math: "V_{0} = e^{−rT} E^{Q}[payoff]", note: "risk-neutral price; under Q the stock drifts at r − q" },
                        { math: "Θ + (r − q)SΔ + ½σ²S²Γ = rV", note: "Black–Scholes PDE in Greeks; Feynman–Kac solves it with the expectation above" }
                    ]
                },
                {
                    title: "Black–Scholes",
                    items: [
                        { math: "S, K, T, r, q, σ", note: "spot, strike, years to expiry, rate, dividend yield, volatility" },
                        { math: "C = Se^{−qT}N(d_{1}) − Ke^{−rT}N(d_{2})", note: "N is the standard normal CDF, φ its density" },
                        { math: "P = Ke^{−rT}N(−d_{2}) − Se^{−qT}N(−d_{1})", note: "the put" },
                        { math: ["d_{1} = ", ["ln(S/K) + (r − q + ½σ²)T", "σ√T"], ",  d_{2} = d_{1} − σ√T"],
                          note: "N(d₂) is the risk-neutral chance of expiring in the money" },
                        { math: "C − P = Se^{−qT} − Ke^{−rT}", note: "put–call parity, from the payoffs alone" },
                        { math: "C = e^{−rT}[F N(d_{1}) − K N(d_{2})]", note: "Black-76 on a forward F, with ln(F/K) + ½σ²T in d₁" },
                        { math: "e^{−rT}N(d_{2}),  Se^{−qT}N(d_{1})", note: "cash-or-nothing call paying 1, asset-or-nothing call" },
                        { math: "C ≈ P ≈ 0.4 Sσ√T", note: "at the money with r = q = 0: S = 100, σ = 20%, T = 1 gives 8.0 against 7.97 exact",
                          checks: [{ fn: "call", args: [100, 100, 0, 0, 0.2, 1], shows: "7.97" }] },
                        { math: "S = K = 100,  r = 5%,  σ = 20%,  T = 1", note: "C = 10.45 and P = 5.57, no dividends",
                          checks: [{ fn: "call", args: [100, 100, 0.05, 0, 0.2, 1], shows: "C = 10.45" },
                                   { fn: "put", args: [100, 100, 0.05, 0, 0.2, 1], shows: "P = 5.57" }] }
                    ]
                },
                {
                    title: "Greeks",
                    head: ["Greek", "Call", "Put", "Sign"],
                    rows: [
                        ["Δ = ∂V/∂S", "e^{−qT}N(d_{1})", "−e^{−qT}N(−d_{1})", "+ / −"],
                        ["Γ = ∂²V/∂S²", [["e^{−qT}φ(d_{1})", "Sσ√T"]], "same", "+"],
                        ["ν = ∂V/∂σ", "Se^{−qT}φ(d_{1})√T", "same", "+"],
                        ["ρ = ∂V/∂r", "KTe^{−rT}N(d_{2})", "−KTe^{−rT}N(−d_{2})", "+ / −"]
                    ]
                },
                {
                    title: "Hedging",
                    items: [
                        { math: "ν = σTS²Γ", note: "vega and gamma are one exposure in different units" },
                        { math: "Δ_{call} − Δ_{put} = e^{−qT}", note: "same strike and expiry; their gamma and vega match" },
                        { math: "PnL ≈ ½ΓS²[(δS/S)² − σ²δt]", note: "a delta-hedged option over δt at implied σ: long gamma earns when moves beat it" },
                        { math: "σ_{day} ≈ σ/16", note: "rule of 16: 16% a year is about 1% a day, since √252 ≈ 15.9" },
                        { math: "σ ≈ 2.5 C/(S√T)", note: "implied volatility from an at-the-money price" }
                    ]
                },
                {
                    title: "Binomial tree",
                    items: [
                        { math: "u = e^{σ√δt},  d = 1/u", note: "Cox–Ross–Rubinstein step" },
                        { math: ["p = ", ["e^{(r−q)δt} − d", "u − d"]], note: "risk-neutral chance of an up step" },
                        { math: "V = e^{−rδt}[pV_{u} + (1 − p)V_{d}]", note: "roll back from expiry; an American option takes the larger of this and exercising" },
                        { math: ["Δ = ", ["V_{u} − V_{d}", "S_{u} − S_{d}"]], note: "the shares that replicate it over one step" }
                    ]
                }
            ]
        },
        {
            title: "Statistics",
            blocks: [
                {
                    title: "Estimation and tests",
                    items: [
                        { math: ["s² = ", ["1", "n − 1"], " ∑(X_{i} − X̄)²"], note: "sample variance; n − 1 makes it unbiased" },
                        { math: "SE(X̄) = s/√n", note: "standard error of the mean" },
                        { math: "X̄ ± 1.96 s/√n", note: "95% confidence interval; 2.576 for 99%" },
                        { math: ["t = ", ["X̄ − μ_{0}", "s/√n"]], note: "one-sample t-test, n − 1 degrees of freedom" },
                        { math: ["t = ", ["X̄_{1} − X̄_{2}", "√(s_{1}²/n_{1} + s_{2}²/n_{2})"]], note: "Welch’s two-sample test" },
                        { math: "θ̂ = argmax ∑ log f(x_{i}; θ)", note: "maximum likelihood; Var(θ̂) ≈ 1/(n I(θ)), I the Fisher information" },
                        { math: "α = P(reject | H_{0}),  1 − β = P(reject | H_{1})", note: "test size and power; β is the type II error" },
                        { math: "α/m", note: "Bonferroni: the level per test for m tests; Benjamini–Hochberg bounds false discoveries instead" },
                        { math: "n = ((z_{α/2} + z_{β})σ/δ)²", note: "sample size to detect a shift δ in the mean" }
                    ]
                },
                {
                    title: "Linear regression",
                    items: [
                        { math: "β̂ = (X^{⊤}X)^{−1}X^{⊤}y", note: "ordinary least squares: minimises ‖y − Xβ‖²" },
                        { math: "Var(β̂) = σ²(X^{⊤}X)^{−1}", note: "σ² estimated by RSS/(n − p − 1), with p regressors and an intercept" },
                        { math: ["β̂ = ", ["Cov(x, y)", "Var(x)"], " = ρ ", ["s_{y}", "s_{x}"]], note: "one regressor; intercept ȳ − β̂x̄" },
                        { math: "R² = 1 − RSS/TSS", note: "share of variance explained; ρ² with one regressor" },
                        { math: "adj R² = 1 − (1 − R²)(n − 1)/(n − p − 1)", note: "charges for every regressor" },
                        { math: "t = β̂_{j}/SE(β̂_{j})", note: "test of one coefficient against 0" },
                        { math: "β̂_{1} → β_{1} + β_{2} Cov(x_{1}, x_{2})/Var(x_{1})", note: "omitted-variable bias from leaving out x₂" },
                        { math: "β̂ → β Var(x)/(Var(x) + σ_{u}²)", note: "noise in a regressor shrinks its slope toward 0" },
                        { math: "b_{y|x} · b_{x|y} = ρ²", note: "the two regression slopes are not reciprocals" },
                        { math: "OLS is BLUE", note: "Gauss–Markov: errors with mean 0, equal variance and no correlation" }
                    ]
                },
                {
                    title: "Machine learning",
                    items: [
                        { math: "E[(y − ŷ)²] = Bias² + Var + σ²", note: "test error: bias, variance and noise" },
                        { math: "β̂ = (X^{⊤}X + λI)^{−1}X^{⊤}y", note: "ridge: shrinks the coefficients; invertible for any λ > 0" },
                        { math: "min ‖y − Xβ‖² + λ‖β‖_{1}", note: "lasso: sets some coefficients to exactly 0" },
                        { math: ["P(y = 1 | x) = ", ["1", "1 + e^{−β·x}"]], note: "logistic regression: log-odds linear in x" },
                        { math: "−∑ [y log p + (1 − y) log(1 − p)]", note: "log loss, which logistic regression minimises" },
                        { math: "λ_{k} / ∑ λ_{j}", note: "PCA: variance share of the k-th eigenvector of the covariance" },
                        { math: "TP/(TP + FP),  TP/(TP + FN)", note: "precision and recall; F1 is their harmonic mean" },
                        { math: "train | gap | test", note: "time-series validation: split by time and purge the overlap, or the future leaks in" }
                    ]
                },
                {
                    title: "Time series",
                    items: [
                        { math: "x_{t} = φx_{t−1} + ε_{t}", note: "AR(1), stationary when |φ| < 1" },
                        { math: "Var(x) = σ²/(1 − φ²),  ρ_{k} = φ^{k}", note: "its variance and autocorrelations" },
                        { math: "x_{t} = ε_{t} + θε_{t−1},  ρ_{1} = θ/(1 + θ²)", note: "MA(1): no autocorrelation past lag 1" },
                        { math: "AR(p): PACF ends at p;  MA(q): ACF ends at q", note: "reading the correlograms" },
                        { math: "Δx_{t} = γx_{t−1} + ∑ δ_{i}Δx_{t−i} + ε_{t}", note: "augmented Dickey–Fuller: γ = 0 is a unit root" },
                        { math: ["h = ", ["ln 2", "−ln φ"]], note: "half-life of mean reversion; φ = 0.9 gives 6.58 periods",
                          checks: [{ fn: "halfLife", args: [0.9], shows: "6.58" }] },
                        { math: "σ_{t}² = ω + αε_{t−1}² + βσ_{t−1}²", note: "GARCH(1, 1): long-run variance ω/(1 − α − β), needs α + β < 1" },
                        { math: "σ_{t}² = λσ_{t−1}² + (1 − λ)r_{t−1}²", note: "EWMA; RiskMetrics uses λ = 0.94 for daily data" },
                        { math: "Q = n(n + 2) ∑_{k≤h} ρ̂_{k}²/(n − k)", note: "Ljung–Box: leftover autocorrelation, χ² with h degrees of freedom" },
                        { math: "x_{t} − βy_{t} stationary", note: "cointegration: two random walks with a mean-reverting spread" },
                        { math: "VR(q) = Var(r_{t} + … + r_{t−q+1}) / q Var(r_{t})", note: "variance ratio: 1 for a random walk, below 1 for mean reversion" }
                    ]
                }
            ]
        },
        {
            title: "Quick reference",
            blocks: [
                {
                    title: "Portfolio",
                    items: [
                        { math: "μ_{p} = w^{⊤}μ,  σ_{p}² = w^{⊤}Σw", note: "return and variance of weights w; Σ the covariance" },
                        { math: "σ_{p}² = w_{1}²σ_{1}² + w_{2}²σ_{2}² + 2w_{1}w_{2}ρσ_{1}σ_{2}", note: "two assets" },
                        { math: ["w_{1} = ", ["σ_{2}² − ρσ_{1}σ_{2}", "σ_{1}² + σ_{2}² − 2ρσ_{1}σ_{2}"]], note: "the two-asset minimum-variance weight" },
                        { math: ["w = ", ["Σ^{−1}𝟏", "𝟏^{⊤}Σ^{−1}𝟏"]], note: "global minimum-variance portfolio; 𝟏 is a vector of ones" },
                        { math: "w ∝ Σ^{−1}(μ − r_{f})", note: "tangency portfolio, the highest Sharpe ratio" },
                        { math: "E[r_{i}] − r_{f} = β_{i}(E[r_{m}] − r_{f})", note: "CAPM; beta = Cov(asset, market)/Var(market)" },
                        { math: "σ_{p}² = σ²(ρ̄ + (1 − ρ̄)/n)", note: "n equal-weight assets of equal vol: the average correlation is the floor" }
                    ]
                },
                {
                    title: "Performance and sizing",
                    items: [
                        { math: "SR = (μ − r_{f})/σ", note: "Sharpe ratio; daily × √252: 0.1 a day is 1.59 a year",
                          checks: [{ fn: "annualSharpe", args: [0.1], shows: "1.59 a year" }] },
                        { math: "t ≈ SR √years", note: "is it skill? a Sharpe of 1 needs 4 years for t = 2",
                          checks: [{ fn: "sharpeT", args: [1, 4], shows: "t = 2" }] },
                        { math: "IR ≈ IC √breadth", note: "fundamental law: IC 0.05 on 400 bets a year gives IR 1",
                          checks: [{ fn: "fundamentalLaw", args: [0.05, 400], shows: "IR 1" }] },
                        { math: "f* = p − (1 − p)/b", note: "Kelly stake at odds b to 1: p = 0.6, b = 1 stakes 20%",
                          checks: [{ fn: "kelly", args: [0.6, 1], shows: "20%" }] },
                        { math: "f* = (μ − r)/σ²", note: "continuous Kelly; growth r + ½SR², and half Kelly keeps ¾ of the excess" },
                        { math: "VaR_{α} = z_{α}σ − μ", note: "normal value at risk over the horizon; z = 2.326 at 99%" },
                        { math: "ES_{α} = σφ(z_{α})/(1 − α) − μ", note: "expected shortfall: 2.67σ at 99%, 2.34σ at 97.5%",
                          checks: [{ fn: "normalES", args: [0.99], shows: "2.67σ" }, { fn: "normalES", args: [0.975], shows: "2.34σ" }] },
                        { math: "σ_{T} = σ√T", note: "square-root-of-time scaling, for independent returns only" },
                        { math: "g ≈ μ − ½σ²", note: "volatility drag: compound growth trails the mean return" },
                        { math: "ln(1 + r) ≈ r − ½r²", note: "log returns add up over time; simple returns add across assets" }
                    ]
                },
                {
                    title: "Linear algebra",
                    items: [
                        { math: "tr A = ∑ λ_{i},  det A = ∏ λ_{i}", note: "eigenvalues; a symmetric A = QΛQ⊤" },
                        { math: [{m: [["a", "b"], ["c", "d"]]}, "^{−1} = ", ["1", "ad − bc"], {m: [["d", "−b"], ["−c", "a"]]}],
                          note: "2 × 2 inverse" },
                        { math: ["λ = ", ["tr ± √(tr² − 4 det)", "2"]], note: "eigenvalues of a 2 × 2 matrix" },
                        { math: "x^{⊤}Ax ≥ 0 for all x", note: "positive semidefinite: no negative eigenvalue, like every covariance" },
                        { math: "Σ = LL^{⊤},  X = LZ", note: "Cholesky: correlate independent normals Z" },
                        { math: "X_{2} = ρZ_{1} + √(1 − ρ²) Z_{2}", note: "two normals with correlation ρ" },
                        { math: "ρ_{13} ≥ ρ_{12}ρ_{23} − √((1 − ρ_{12}²)(1 − ρ_{23}²))",
                          note: "lowest consistent correlation: 0.9 and 0.9 force at least 0.62",
                          checks: [{ fn: "corrFloor", args: [0.9, 0.9], shows: "0.62" }] },
                        { math: "H = X(X^{⊤}X)^{−1}X^{⊤},  H² = H", note: "projection onto the columns of X; fitted values Hy" },
                        { math: "∂(a^{⊤}x)/∂x = a,  ∂(x^{⊤}Ax)/∂x = (A + A^{⊤})x", note: "gradients for least squares and portfolios" }
                    ]
                },
                {
                    title: "Calculus and series",
                    items: [
                        { math: "f(x + h) ≈ f(x) + f′(x)h + ½f″(x)h²", note: "Taylor; behind delta-gamma approximations" },
                        { math: "e^{x} = ∑ x^{n}/n!,  ln(1 + x) = x − x²/2 + x³/3 − …", note: "series to know" },
                        { math: "∑_{k≥0} r^{k} = 1/(1 − r),  ∑_{k≥1} kr^{k−1} = 1/(1 − r)²", note: "geometric series, |r| < 1" },
                        { math: "∑ k = n(n + 1)/2,  ∑ k² = n(n + 1)(2n + 1)/6", note: "sums from 1 to n" },
                        { math: "∫ e^{−x²/2} dx = √(2π)", note: "over the whole line; Γ(½) = √π" },
                        { math: "n! ≈ √(2πn) (n/e)^{n}", note: "Stirling" },
                        { math: "(1 + x/n)^{n} → e^{x}", note: "continuous compounding" },
                        { math: "∇f = λ∇g", note: "Lagrange: optimise f subject to g = 0" },
                        { math: "∫ u dv = uv − ∫ v du", note: "integration by parts" }
                    ]
                },
                {
                    title: "Numbers to know",
                    items: [
                        { math: "N(1) = 0.8413", note: "±1σ holds 68.3%, ±2σ 95.4%, ±3σ 99.7%",
                          checks: [{ fn: "normCdf", args: [1], shows: "N(1) = 0.8413" }, { fn: "normWithin", args: [1], shows: "68.3%" },
                                   { fn: "normWithin", args: [2], shows: "95.4%" }, { fn: "normWithin", args: [3], shows: "99.7%" }] },
                        { math: "N(1.645) = 0.95,  N(1.96) = 0.975", note: "90% and 95% two-sided intervals",
                          checks: [{ fn: "normCdf", args: [1.645], shows: "N(1.645) = 0.95" },
                                   { fn: "normCdf", args: [1.96], shows: "N(1.96) = 0.975" }] },
                        { math: "N(2.326) = 0.99,  N(2.576) = 0.995", note: "99% one-sided (VaR) and two-sided",
                          checks: [{ fn: "normCdf", args: [2.326], shows: "N(2.326) = 0.99" },
                                   { fn: "normCdf", args: [2.576], shows: "N(2.576) = 0.995" }] },
                        { math: "φ(0) = 1/√(2π) ≈ 0.3989", note: "the 0.4 in at-the-money prices",
                          checks: [{ fn: "normPdf", args: [0], shows: "0.3989" }] },
                        { math: "E|Z| = √(2/π) ≈ 0.798", note: "mean absolute move; E[max(Z₁, Z₂)] = 1/√π ≈ 0.564",
                          checks: [{ fn: "meanAbsNormal", args: [], shows: "0.798" }, { fn: "meanMaxNormals", args: [], shows: "0.564" }] },
                        { math: "√252 ≈ 15.87", note: "trading days a year: annualise daily vol and Sharpe",
                          checks: [{ fn: "sqrt", args: [252], shows: "15.87" }] },
                        { math: "ln 2 ≈ 0.693", note: "rule of 72: doubling takes about 72/rate years; at 6%, 11.9",
                          checks: [{ fn: "ln", args: [2], shows: "0.693" }, { fn: "doublingYears", args: [0.06], shows: "11.9" }] },
                        { math: "e ≈ 2.718,  1/e ≈ 0.368", note: "secretary and derangement limits",
                          checks: [{ fn: "exp", args: [1], shows: "e ≈ 2.718" }, { fn: "exp", args: [-1], shows: "1/e ≈ 0.368" }] },
                        { math: "γ ≈ 0.5772", note: "Euler’s constant: 1 + ½ + … + 1/n ≈ ln n + γ",
                          checks: [{ fn: "eulerGamma", args: [], shows: "γ ≈ 0.5772" }] },
                        { math: "2^{10} = 1024 ≈ 10³", note: "powers of two for mental maths" },
                        { math: "1 bp = 0.01%", note: "a basis point" }
                    ]
                }
            ]
        }
    ]
}
