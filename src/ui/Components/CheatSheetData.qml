pragma Singleton
import QtQml

// the sheet's text, where ^{} and _{} raise and lower (^x, _x one character), [top, bottom] is a
// fraction, {m: rows} a matrix, over(n, k) a binomial; H keeps asks; tst_app uifigures redoes checks
QtObject {
    id: sheetData

    readonly property int mathSize: 17
    readonly property int scriptSize: 15
    readonly property int noteSize: 14
    readonly property int titleSize: 13
    readonly property int headSize: 12

    // one- and two-letter runs are variables and turn italic, except these words and names
    readonly property var upright: ["ln", "tr", "if", "or", "in", "to", "of", "on", "at", "by", "is", "as", "an",
        "no", "bp", "SE", "ES", "AR", "MA", "IR", "IC", "SR", "TP", "FP", "FN", "VR", "km"]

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

    function over(n, k) { return {m: [[n], [k]]} }

    readonly property var tabs: [
        {
            title: "Probability",
            blocks: [
                {
                    title: "Chances",
                    items: [
                        { name: "Bayes’ rule", math: ["P(A | B) = ", ["P(B | A) P(A)", "P(B)"]], note: "prior P(A), evidence B" },
                        { name: "Bayes, odds form", math: ["odds after = odds before × ", ["P(E | H)", "P(E | not H)"]],
                          note: "each head doubles the odds of a two-headed coin" },
                        { name: "Fréchet bounds", math: "P(A) + P(B) − 1 ≤ P(A ∩ B) ≤ min(P(A), P(B))",
                          note: "whatever links them: 0.7 and 0.6 overlap by 0.3 to 0.6" },
                        { name: "Sums mod m", math: "P(S = r mod m) = 1/m",
                          note: "if one independent term is uniform mod m: a dice sum divides by 6 with chance 1/6" },
                        { name: "Birthday problem", math: "1 − ∏_{k<n}(1 − k/365) ≈ 1 − e^{−n(n−1)/730}",
                          note: "n = 23 gives 0.507, the approximation 0.500",
                          checks: [{ fn: "birthday", args: [23], shows: "n = 23 gives 0.507" }] }
                    ]
                },
                {
                    title: "Averages",
                    items: [
                        { name: "Linearity", math: "E[X_{1} + … + X_{n}] = E[X_{1}] + … + E[X_{n}]", note: "even when the X are dependent" },
                        { name: "Indicator variables", math: "E[count] = ∑ P(A_{i})", note: "a shuffle leaves 1 card in place on average" },
                        { name: "Tower law", math: "E[X] = E[E[X | Y]]", note: "condition on whatever makes it easy" },
                        { name: "Tail-sum formula", math: "E[X] = ∑_{k≥1} P(X ≥ k)", note: "X = 0, 1, 2, …; ∫ P(X > x) dx if continuous" },
                        { name: "Exchangeability", math: "E[X_{1} / ∑ X_{i}] = 1/n", note: "alike positive variables share evenly" },
                        { name: "Record values", math: "E[records] = 1 + ½ + … + 1/n", note: "value i beats all before it with chance 1/i" },
                        { name: "Wald’s identity", math: "E[S_{T}] = E[T] E[X]", note: "iid steps X added up to a stopping time T" }
                    ]
                },
                {
                    title: "How long until",
                    items: [
                        { name: "First-step analysis", math: "m_{i} = 1 + ∑_{j} P_{ij} m_{j}", note: "expected steps to the goal, where m = 0" },
                        { name: "Run of k heads", math: "2^{k+1} − 2", note: "2, 6, 14, 30 flips",
                          checks: [{ fn: "pattern", args: ["HH"], shows: "2, 6" }, { fn: "pattern", args: ["HHHH"], shows: "2, 6, 14, 30" }] },
                        { name: "Pattern waiting time", math: "∑ 2^{k}",
                          note: "over each k where its first k letters match its last k: HH 6, HT 4, HHH 14, HTH 10",
                          checks: [{ fn: "pattern", args: ["HH"], shows: "HH 6" }, { fn: "pattern", args: ["HT"], shows: "HT 4" },
                                   { fn: "pattern", args: ["HHH"], shows: "HHH 14" }, { fn: "pattern", args: ["HTH"], shows: "HTH 10" }] },
                        { name: "Coupon collector", math: "n(1 + ½ + … + 1/n)", note: "all 6 faces of a die take 14.7 rolls",
                          checks: [{ fn: "coupon", args: [6], shows: "14.7 rolls" }] },
                        { name: "Negative hypergeometric", math: [["n + 1", "r + 1"]], note: "first of r among n, no replacement: the first ace comes at 10.6",
                          checks: [{ fn: "firstSpecial", args: [52, 4], shows: "10.6" }] },
                        { name: "Inspection paradox", math: "E[T²]/(2E[T])", note: "mean wait at a random moment for gaps T: at least half the mean gap" },
                        { name: "Memoryless", math: "P(X > s + t | X > s) = P(X > t)", note: "only the exponential and the geometric" }
                    ]
                },
                {
                    title: "Who gets there first",
                    items: [
                        { name: "Taking turns", math: [["p", "p + q − pq"]], note: "chances p and q a go; 2/3 for the first with a fair coin" },
                        { name: "Deuce", math: [["p²", "p² + q²"]], note: "win by two from level; a/(a + b) when rounds win with a, lose with b, else repeat" },
                        { name: "Gambler’s ruin", math: [["i", "N"]], note: "N before 0 from i, fair game; lasts i(N − i) steps" },
                        { name: "Biased ruin", math: [["1 − (q/p)^{i}", "1 − (q/p)^{N}"]], note: "up with chance p, down with q = 1 − p" },
                        { name: "Ballot theorem", math: [["a − b", "a + b"]], note: "a votes to b < a: strictly ahead throughout" },
                        { name: "Competing exponentials", math: "min(X_{i}) ∼ Exponential(∑ λ_{i})", note: "each rings first with chance its λ over the total" },
                        { name: "Penney’s game", math: "(not B) A B beats A B C", note: "7 to 1 over HHH, 3 to 1 over HHT, 2 to 1 over HTH" },
                        { name: "Absorption probability", math: "h_{i} = ∑_{j} P_{ij}h_{j}", note: "reaching A before B, with h = 1 on A and 0 on B" }
                    ]
                },
                {
                    title: "Stop or go on",
                    items: [
                        { name: "Rerolling a die", math: "v_{k+1} = E[max(X, v_{k})]",
                          note: "a die: 3.5, 4.25, 4.67, 4.94 for k = 0 to 3; keep X above vₖ",
                          checks: [{ fn: "reroll", args: [1], shows: "3.5, 4.25" }, { fn: "reroll", args: [2], shows: "3.5, 4.25, 4.67" },
                                   { fn: "reroll", args: [3], shows: "3.5, 4.25, 4.67, 4.94" }] },
                        { name: "One-step lookahead", math: "stop at (1 − q)g/q", note: "stop when a go risks more than it adds: a die whose 1 wipes you out, at 20" },
                        { name: "Secretary problem", math: "P(best) → 1/e ≈ 0.368", note: "let n/e go by, then take the first that beats them all",
                          checks: [{ fn: "exp", args: [-1], shows: "0.368" }] },
                        { name: "Optional stopping", math: "E[M_{T}] = M_{0}", note: "M a martingale; T bounded, or E[T] finite and the steps bounded" }
                    ]
                },
                {
                    title: "Extremes and gaps",
                    items: [
                        { name: "Max and min", math: "P(max ≤ x) = F(x)^{n},  P(min > x) = (1 − F(x))^{n}", note: "n independent draws from F" },
                        { name: "Order statistics", math: ["E[U_{(k)}] = ", ["k", "n + 1"]], note: "of n uniforms; Beta(k, n − k + 1)" },
                        { name: "Two uniforms", math: "E|U − V| = 1/3", note: "the larger averages 2/3" },
                        { name: "Meeting problem", math: "1 − (1 − t)²", note: "two uniforms within t; 7/16 at t = ¼" },
                        { name: "Irwin–Hall", math: "1/n!", note: "n uniforms; it takes e on average to pass 1" },
                        { name: "Broken stick", math: "1/9,  5/18,  11/18", note: "mean pieces, two cuts; 1/4 make a triangle" },
                        { name: "Spacings", math: "(1 − (n + 1)t)^{n}", note: "n cuts of a stick of length 1: every piece longer than t" },
                        { name: "Semicircle problem", math: "n/2^{n−1}", note: "one half holds all n random points" },
                        { name: "Uniform in a ball", math: "P(R ≤ r) = r^{d}", note: "in a disc, 2/3 from the centre on average" },
                        { name: "Inverse transform", math: "F^{−1}(U) ∼ F", note: "from a uniform U; F(X) is uniform, for continuous F" }
                    ]
                },
                {
                    title: "In the long run",
                    items: [
                        { name: "Stationary distribution", math: "πP = π,  ∑ π_{i} = 1", note: "share of time in each state; back to i in 1/πᵢ steps" },
                        { name: "Detailed balance", math: "π_{i}P_{ij} = π_{j}P_{ji}", note: "makes π stationary; on a graph π ∝ degree" },
                        { name: "Two-state chain", math: [{m: [["1 − a", "a"], ["b", "1 − b"]]}, "  ⇒  π = ", ["(b, a)", "a + b"]], note: "left with chances a and b" },
                        { name: "Random walk", math: "E|S_{n}| ≈ √(2n/π)", note: "0.8√n from the start after n steps",
                          checks: [{ fn: "meanAbsNormal", args: [], shows: "0.8" }] },
                        { name: "Pólya’s theorem", math: "P(return to 0) = 1 (d ≤ 2),  0.34 (d = 3)", note: "random walks return only up to the plane" },
                        { name: "Pólya urn", math: "red share → Uniform(0, 1)", note: "from one red and one blue ball" },
                        { name: "Branching process", math: "s = ∑ p_{k}s^{k}", note: "dies out with the smallest root s; surely if the mean is 1 or less" },
                        { name: "Central limit theorem", math: ["√n ", ["X̄_{n} − μ", "σ"], " → N(0, 1)"], note: "a mean of n draws has sd σ/√n" }
                    ]
                },
                {
                    title: "Spread and dependence",
                    items: [
                        { name: "Variance", math: "Var(X) = E[X²] − (E[X])²", note: "Var(aX + b) = a² Var(X)" },
                        { name: "Covariance", math: "Cov(X, Y) = E[XY] − E[X] E[Y]", note: "0 if independent; not the other way round" },
                        { name: "Variance of a sum", math: "Var(∑ X_{i}) = ∑ Var(X_{i}) + 2 ∑_{i<j} Cov(X_{i}, X_{j})", note: "variances add when independent; sds only at ρ = 1" },
                        { name: "Law of total variance", math: "Var(X) = E[Var(X | Y)] + Var(E[X | Y])", note: "within groups plus between groups" },
                        { name: "Popoviciu’s bound", math: "Var(X) ≤ (b − a)²/4", note: "on [a, b], with half at each end" },
                        { name: "Sums of normals", math: "N(μ_{1}, σ_{1}²) + N(μ_{2}, σ_{2}²) = N(μ_{1} + μ_{2}, σ_{1}² + σ_{2}²)",
                          note: "independent; Poissons add too, rates and all" },
                        { name: "Conditional normal", math: "X | Y = y ∼ N(μ_{X} + ρ(σ_{X}/σ_{Y})(y − μ_{Y}), (1 − ρ²)σ_{X}²)", note: "regression to the mean" },
                        { name: "Orthant probability", math: "¼ + arcsin ρ/(2π)", note: "standard normals; 1/3 at ρ = ½" },
                        { name: "Rotational symmetry", math: "P(wedge) = angle/(2π)", note: "a pair of independent standard normals points anywhere alike" }
                    ]
                },
                {
                    title: "Bounds",
                    items: [
                        { name: "Markov", math: "P(X ≥ a) ≤ E[X]/a", note: "for X ≥ 0" },
                        { name: "Chebyshev", math: "P(|X − μ| ≥ kσ) ≤ 1/k²", note: "any law: 1/4 at 2σ, 1/9 at 3σ" },
                        { name: "Jensen", math: "E[f(X)] ≥ f(E[X])", note: "for convex f" },
                        { name: "Cauchy–Schwarz", math: "|E[XY]| ≤ √(E[X²] E[Y²])", note: "so a correlation lies in [−1, 1]" }
                    ]
                }
            ]
        },
        {
            title: "Counting & numbers",
            blocks: [
                {
                    title: "Distributions",
                    wide: true,
                    head: ["Distribution", "Models", "PMF or PDF", "Mean", "Variance", "MGF"],
                    prose: [1],
                    rows: [
                        ["Binomial(n, p)", "successes in n independent trials", [over("n", "k"), " p^{k}(1 − p)^{n−k}"], "np", "np(1 − p)",
                         "(1 − p + pe^{t})^{n}"],
                        ["Hypergeometric(N, K, n)", "successes in n draws without replacement, K good among N; p\u00a0=\u00a0K/\u2060N",
                         [["C(K, k) C(N − K, n − k)", "C(N, n)"]], [["nK", "N"]], ["np(1 − p) ", ["N − n", "N − 1"]],
                         "no closed form"],
                        ["Geometric(p)", "trials up to the first success", "(1 − p)^{k−1}p,  k ≥ 1",
                         [["1", "p"]], [["1 − p", "p²"]], [["pe^{t}", "1 − (1 − p)e^{t}"]]],
                        ["Neg. binomial(r, p)", "trials up to the r-th success", [over("k − 1", "r − 1"), " p^{r}(1 − p)^{k−r}"],
                         [["r", "p"]], [["r(1 − p)", "p²"]], "(pe^{t}/(1 − (1 − p)e^{t}))^{r}"],
                        ["Poisson(λ)", "count of rare events at rate λ", [["e^{−λ}λ^{k}", "k!"]], "λ", "λ",
                         "exp(λ(e^{t} − 1))"],
                        ["Exponential(λ)", "waiting time at rate λ; memoryless", "λe^{−λx},  x ≥ 0", [["1", "λ"]],
                         [["1", "λ²"]], [["λ", "λ − t"]]],
                        ["Gamma(k, λ)", "sum of k independent exponential waits", [["λ^{k}x^{k−1}e^{−λx}", "Γ(k)"]], [["k", "λ"]], [["k", "λ²"]],
                         "(λ/(λ − t))^{k}"],
                        ["Normal(μ, σ²)", "sums of many small independent effects", [["1", "σ√(2π)"], " e^{−(x−μ)²/(2σ²)}"], "μ", "σ²",
                         "exp(μt + ½σ²t²)"],
                        ["Lognormal(μ, σ²)", "the exponential of a normal: prices, sizes", [["1", "xσ√(2π)"], " e^{−(ln x−μ)²/(2σ²)}"],
                         "e^{μ+σ²/2}", "(e^{σ²} − 1)e^{2μ+σ²}", "none; E[X^{n}] = e^{nμ+n²σ²/2}"],
                        ["Beta(a, b)", "a probability with a prior; uniform order statistics", [["x^{a−1}(1 − x)^{b−1}", "B(a, b)"]],
                         [["a", "a + b"]], [["ab", "(a + b)²(a + b + 1)"]], "no closed form"]
                    ]
                },
                {
                    title: "Counting",
                    items: [
                        { name: "Pairs", math: "n(n − 1)/2", note: "handshakes, games in a round robin: 45 for 10",
                          checks: [{ fn: "choose", args: [10, 2], shows: "45" }] },
                        { name: "Stars and bars", math: [over("n + r − 1", "r − 1")], note: "n alike items in r boxes; n − 1 over r − 1 if none is empty" },
                        { name: "Lattice paths", math: [over("m + n", "m")], note: "shortest ways across an m by n grid" },
                        { name: "No two adjacent", math: [over("n − k + 1", "k")], note: "k of n in a row, no two side by side" },
                        { name: "Circular seating", math: "(n − 1)!", note: "(n − 1)! ways; two given people sit together with chance 2/(n − 1)" },
                        { name: "Derangements", math: "D_{n} = (n − 1)(D_{n−1} + D_{n−2}) ≈ n!/e", note: "0, 1, 2, 9, 44, 265",
                          checks: [{ fn: "derangements", args: [5], shows: "0, 1, 2, 9, 44" }, { fn: "derangements", args: [6], shows: "265" }] },
                        { name: "Pigeonhole principle", math: "k(m − 1) + 1", note: "items that force m of one kind among k kinds" }
                    ]
                },
                {
                    title: "Binomial identities",
                    items: [
                        { name: "Pascal’s rule", math: [over("n", "k"), " = ", over("n − 1", "k − 1"), " + ", over("n − 1", "k")],
                          note: "a given item is in or out: 10 = 4 + 6" },
                        { name: "Absorption identity", math: ["k ", over("n", "k"), " = n ", over("n − 1", "k − 1")], note: "counted from either end" },
                        { name: "Row sums", math: ["∑_{k} ", over("n", "k"), " = 2^{n},  ∑_{k} k ", over("n", "k"), " = n2^{n−1}"],
                          note: "0 with alternating signs" },
                        { name: "Hockey stick", math: ["∑_{k≤i≤n} ", over("i", "k"), " = ", over("n + 1", "k + 1")], note: "1 + 3 + 6 + 10 = 20",
                          checks: [{ fn: "choose", args: [6, 3], shows: "1 + 3 + 6 + 10 = 20" }] },
                        { name: "Vandermonde’s identity", math: ["∑_{i} ", over("m", "i"), over("n", "r − i"), " = ", over("m + n", "r")],
                          note: "so row n squared adds to the middle of row 2n: 1 + 4 + 1 = 6",
                          checks: [{ fn: "choose", args: [4, 2], shows: "1 + 4 + 1 = 6" }] },
                        { name: "Binomial theorem", math: ["(x + y)^{n} = ∑_{k} ", over("n", "k"), " x^{k}y^{n−k}"], note: "" },
                        { name: "Catalan numbers", math: [["1", "n + 1"], " ", over("2n", "n")], note: "paths that never dip below 0: 1, 2, 5, 14, 42",
                          checks: [{ fn: "catalan", args: [5], shows: "1, 2, 5, 14, 42" }] }
                    ]
                },
                {
                    title: "Sums and series",
                    items: [
                        { name: "Arithmetic series", math: "1 + 2 + … + n = n(n + 1)/2", note: "any even steps: terms × (first + last)/2" },
                        { name: "Sum of squares", math: "∑ k² = n(n + 1)(2n + 1)/6", note: "385 up to 10",
                          checks: [{ fn: "powerSum", args: [2, 10], shows: "385" }] },
                        { name: "Sum of cubes", math: "∑ k³ = (n(n + 1)/2)²", note: "the first sum, squared" },
                        { name: "Odd numbers", math: "1 + 3 + … + (2n − 1) = n²", note: "" },
                        { name: "Geometric series", math: "1 + r + … + r^{n−1} = (1 − r^{n})/(1 − r)", note: "for ever, 1/(1 − r) when |r| < 1" },
                        { name: "Arithmetico-geometric", math: "∑_{k≥1} kr^{k} = r/(1 − r)²", note: "with k² in front, r(1 + r)/(1 − r)³" },
                        { name: "Telescoping", math: "∑_{k≤n} 1/(k(k + 1)) = 1 − 1/(n + 1)", note: "split into 1/k − 1/(k + 1)" },
                        { name: "Harmonic numbers", math: "1 + ½ + … + 1/n ≈ ln n + 0.577", note: "2.45 at 6, 2.93 at 10, 5.19 at 100",
                          checks: [{ fn: "eulerGamma", args: [], shows: "0.577" }, { fn: "harmonic", args: [6], shows: "2.45" },
                                   { fn: "harmonic", args: [10], shows: "2.45 at 6, 2.93" }, { fn: "harmonic", args: [100], shows: "5.19" }] },
                        { name: "Basel problem", math: "∑ 1/k² = π²/6,  1 − ½ + ⅓ − … = ln 2", note: "1.645; the alternating harmonic series gives ln 2 = 0.693",
                          checks: [{ fn: "ln", args: [2], shows: "0.693" }] },
                        { name: "Exponential series", math: "e^{x} = ∑ x^{k}/k!,  (1 + x/n)^{n} → e^{x}", note: "so (1 − 1/n)ⁿ → 0.368",
                          checks: [{ fn: "exp", args: [-1], shows: "0.368" }] },
                        { name: "Log series", math: "ln(1 + x) = x − x²/2 + x³/3 − …", note: "|x| < 1" },
                        { name: "Stirling’s formula", math: "n! ≈ √(2πn) (n/e)^{n}", note: "0.8% low at n = 10",
                          checks: [{ fn: "stirlingShort", args: [10], shows: "0.8%" }] }
                    ]
                },
                {
                    title: "Number facts",
                    items: [
                        { name: "Divisor count", math: "p^{a}q^{b} has (a + 1)(b + 1)", note: "odd only for squares: 10 of 100 lockers stay open",
                          checks: [{ fn: "oddDivisors", args: [100], shows: "10" }] },
                        { name: "Legendre’s formula", math: "⌊n/5⌋ + ⌊n/25⌋ + …", note: "zeros at the end of n!; 24 for 100!", checks: [{ fn: "zerosOfFactorial", args: [100], shows: "24" }] },
                        { name: "Casting out nines", math: "n ≡ digit sum (mod 9)", note: "last digits of powers repeat every 4" },
                        { name: "Digit count", math: "k·10^{k−1}", note: "times each of 1 to 9 is written below 10ᵏ: 300 below 1000",
                          checks: [{ fn: "digitCount", args: [1000], shows: "1 to 9 is written below 10ᵏ: 300" }] },
                        { name: "Prime counts", math: "25, 168", note: "below 100 and below 1000",
                          checks: [{ fn: "primesBelow", args: [100], shows: "25" }, { fn: "primesBelow", args: [1000], shows: "25, 168" }] },
                        { name: "Information bound", math: "b^{k} ≥ cases", note: "k tests with b outcomes: 12 coins in 3 weighings, 1000 bottles with 10 tasters" },
                        { name: "Egg drop", math: "k(k + 1)/2 ≥ floors", note: "two eggs; 14 drops for 100 floors", checks: [{ fn: "eggDrops", args: [100], shows: "14" }] },
                        { name: "Lazy caterer", math: "1 + n(n + 1)/2", note: "most regions from n lines" },
                        { name: "Knockout tournament", math: "n − 1", note: "matches to one winner, breaks of a chocolate bar" },
                        { name: "Clock hands", math: "|30h − 5.5m|°", note: "they meet every 720/11 ≈ 65.5 minutes" },
                        { name: "Harmonic mean", math: "2ab/(a + b)", note: "out at a, back at b; hours a and b alone, ab/(a + b) together" }
                    ]
                }
            ]
        },
        {
            title: "Trading",
            blocks: [
                {
                    title: "Odds and sizing",
                    items: [
                        { name: "Expected value", math: "E = p·win − (1 − p)·loss", note: "a bet is worth it when p > loss/(win + loss)" },
                        { name: "Odds", math: "b to 1 ⇒ p = 1/(b + 1)", note: "b to 1 against; 3 to 1 is 25%, decimal odds d mean 1/d" },
                        { name: "Dutch book", math: "∑ 1/d < 1", note: "decimal odds over every outcome: stake ∝ 1/d for a sure profit" },
                        { name: "Kelly criterion", math: "f* = p − (1 − p)/b", note: "edge over odds; at even money 2p − 1: p = 0.6 stakes 20%",
                          checks: [{ fn: "kelly", args: [0.6, 1], shows: "20%" }] },
                        { name: "Continuous Kelly", math: "f* = (μ − r)/σ²", note: "growth r + ½SR²; half Kelly keeps ¾ of the excess" },
                        { name: "Volatility drag", math: "(1 + x)(1 − x) = 1 − x²", note: "compound growth is about μ − ½σ²" },
                        { name: "Laplace’s rule", math: "(s + 1)/(n + 2)", note: "the next success after s in n, from a uniform prior" },
                        { name: "Rule of three", math: "0 in n ⇒ p ≤ 3/n", note: "95% confidence" }
                    ]
                },
                {
                    title: "Quoting",
                    items: [
                        { name: "Interval width", math: "μ ± σ", note: "holds the truth 68% of the time; ±0.67σ 50%, ±1.28σ 80%, ±1.64σ\u00a090%",
                          checks: [{ fn: "normWithin", args: [1], shows: "68%" }, { fn: "normWithin", args: [0.67], shows: "±0.67σ 50%" },
                                   { fn: "normWithin", args: [1.28], shows: "±1.28σ 80%" }, { fn: "normWithin", args: [1.64], shows: "±1.64σ\u00a090%" }] },
                        { name: "Fair value", math: "shown + hidden × mean", note: "move the middle by what each reveal says" },
                        { name: "Adverse selection", math: "bid = E[V | they sell],  ask = E[V | they buy]", note: "what V is worth once you have traded" },
                        { name: "Inventory skew", math: "middle − position × risk", note: "both quotes down when long, up when short" },
                        { name: "Microprice", math: [["bid × ask size + ask × bid size", "bid size + ask size"]], note: "leans to the thinner side" },
                        { name: "Net asset value", math: "∑ shares × price / units", note: "sell the fund above it, buy it below; its move is ∑ weight × move" }
                    ]
                },
                {
                    title: "Games",
                    items: [
                        { name: "Mixed strategy", math: ["p = ", ["d − c", "a − b − c + d"]], note: "chance of row 1 in (a b | c d) that leaves the other side indifferent" },
                        { name: "First-price auction", math: [["n − 1", "n"], " v"], note: "first price, n uniform values; bid v if the second price is paid" },
                        { name: "Winner’s curse", math: "E[V | win at b] = b/2", note: "V uniform from 0: worth it only if V is worth over twice to you" },
                        { name: "Median voter", math: "the median", note: "the closest guess wins: take the median; reply one step to the longer side" },
                        { name: "Subtraction game", math: "n mod (k + 1)", note: "take 1 to k in turn, the last one wins: leave a multiple of k + 1" },
                        { name: "Red–black game", math: "2.62", note: "26 red +1, 26 black −1, stop when you like",
                          checks: [{ fn: "deckGame", args: [26, 26], shows: "2.62" }] }
                    ]
                },
                {
                    title: "Dice",
                    head: ["Roll", "Mean", "SD"],
                    prose: [0],
                    rows: [
                        ["one die, variance 35/12", "3.5", "1.71"],
                        ["sum of n dice", "3.5n", "1.71√n"],
                        ["higher of two; lower of two", "4.47;  2.53", "1.40"],
                        ["highest of three", "4.96", "1.14"],
                        ["gap between two", "1.94", "1.43"],
                        ["product of two", "12.25", "8.94"],
                        ["one n-sided die", "(n + 1)/2", "√((n² − 1)/12)"]
                    ],
                    checks: [["max", 1, "sd", "1.71"], ["max", 2, "", "4.47"], ["min", 2, "", "2.53"], ["max", 2, "sd", "1.40"],
                             ["max", 3, "", "4.96"], ["max", 3, "sd", "1.14"], ["gap", 2, "", "1.94"], ["gap", 2, "sd", "1.43"],
                             ["product", 2, "", "12.25"], ["product", 2, "sd", "8.94"]].map(([of, n, sd, shows]) =>
                        ({ fn: "dice", args: sd ? [of, n, sd] : [of, n], shows })),
                    items: [
                        { name: "Sum of two dice", math: "P(s) = (6 − |s − 7|)/36", note: "three make 3 to 10 in 1, 3, 6, 10, 15, 21, 25, 27 of 216" },
                        { name: "Higher roll", math: "(n − 1)/(2n)", note: "two n-sided dice: 5/12, and a tie 1/6" }
                    ]
                },
                {
                    title: "Coins",
                    items: [
                        { name: "Heads in n flips", math: "n/2 ± √n/2", note: "mean and sd: 50 ± 5 for 100" },
                        { name: "Central binomial", math: "1/√(πn/2)", note: "24.6% in 10 flips, 8.0% in 100",
                          checks: [{ fn: "heads", args: [10, 5], shows: "24.6%" }, { fn: "heads", args: [100, 50], shows: "8.0%" }] },
                        { name: "Pascal’s triangle", math: "1 4 6 4 1 | 1 5 10 10 5 1 | 1 6 15 20 15 6 1", note: "heads in 4, 5 and 6 flips, over 16, 32 and 64" },
                        { name: "Von Neumann’s trick", math: "HT → H,  TH → T", note: "a fair flip from a biased coin; otherwise flip twice again" }
                    ]
                },
                {
                    title: "Cards",
                    head: ["Five cards", "Chance", "Five cards", "Chance"],
                    prose: [0, 2],
                    asks: [0, 2],
                    rows: [
                        ["pair", "42.3%", "flush", "0.20%"],
                        ["two pair", "4.75%", "full house", "0.14%"],
                        ["three alike", "2.11%", "four alike", "0.024%"],
                        ["straight", "0.39%", "straight flush", "0.0015%"]
                    ],
                    checks: [["pair", "42.3%"], ["two pair", "4.75%"], ["three alike", "2.11%"], ["straight", "0.39%"], ["flush", "0.20%"],
                             ["full house", "0.14%"], ["four alike", "0.024%"], ["straight flush", "0.0015%"]].map(([hand, shows]) =>
                        ({ fn: "poker", args: [hand], shows })),
                    items: [
                        { name: "One card", math: "7 ± 3.74", note: "A = 1 to K = 13: mean and sd; the deck adds to 364",
                          checks: [{ fn: "cardSum", args: [1], shows: "7 ± 3.74" }] },
                        { name: "Sum of n cards", math: "7n ± 3.74√(n(52 − n)/51)", note: "28 ± 7.3 for four",
                          checks: [{ fn: "cardSum", args: [4], shows: "28 ± 7.3" }] },
                        { name: "Next card matches", math: "1/17,  4/17,  25/51", note: "in rank, suit, colour" },
                        { name: "Hand counts", math: "1326,  2,598,960", note: "of two and of five",
                          checks: [{ fn: "choose", args: [52, 2], shows: "1326" }, { fn: "choose", args: [52, 5], shows: "2,598,960" }] }
                    ]
                },
                {
                    title: "Mental maths",
                    head: ["n", "1/n", "n", "Square", "x", "Value"],
                    asks: [0, 2, 4],
                    rows: [[6, 13, 2], [7, 14, 3], [13, 16, 5], [14, 17, 6], [16, 18, 7], [17, 19, 10]].map(([n, s, x]) =>
                        ["" + n, (1 / n).toFixed(4), "" + s, "" + s * s, "√" + x, Math.sqrt(x).toFixed(3)]),
                    items: [
                        { name: "Squares ending in 5", math: "(10t + 5)² = 100t(t + 1) + 25", note: "85² = 7225" },
                        { name: "Square roots", math: "√(a² + b) ≈ a + b/(2a)", note: "√83 ≈ 9.11" },
                        { name: "Powers", math: "2^{10} ≈ 10³,  3^{6} = 729,  7^{4} = 2401", note: "log₁₀ 2 = 0.301, ln\u00a010\u00a0=\u00a02.303" },
                        { name: "Rule of 72", math: "72/rate years", note: "ln 2 ≈ 0.693; at 6%, 11.9 years",
                          checks: [{ fn: "ln", args: [2], shows: "0.693" }, { fn: "doublingYears", args: [0.06], shows: "11.9" }] }
                    ]
                },
                {
                    title: "Anchors for estimates",
                    head: ["People", "Millions", "Earth and space", "Size"],
                    prose: [0, 2],
                    asks: [0, 2],
                    rows: [
                        ["world", "8,300", "Earth’s radius", "6,370 km"],
                        ["US", "340", "round the equator", "40,000 km"],
                        ["UK", "69", "its surface, 71% sea", "510 million km²"],
                        ["Netherlands", "18", "to the Moon", "384,000 km"],
                        ["London", "9", "to the Sun", "150 million km"],
                        ["New York", "8.6", "seconds in a year", "31.5 million"],
                        ["Chicago", "2.7", "ball of radius r", "4.19r³"],
                        ["Amsterdam", "0.9", "balls poured in a box", "64% full"]
                    ],
                    items: [
                        { name: "Little’s law", math: "arrivals × stay", note: "10 a minute for half an hour: 300 inside" },
                        { name: "Fermi estimates", math: "m/f to mf", note: "guesses good to ×f; a product of four at ×1.5 is good to ×2.25" }
                    ]
                },
                {
                    title: "Normal numbers",
                    items: [
                        { name: "68–95–99.7 rule", math: "68.3%,  95.4%,  99.7%", note: "N(1) = 0.8413",
                          checks: [{ fn: "normCdf", args: [1], shows: "N(1) = 0.8413" }, { fn: "normWithin", args: [1], shows: "68.3%" },
                                   { fn: "normWithin", args: [2], shows: "95.4%" }, { fn: "normWithin", args: [3], shows: "99.7%" }] },
                        { name: "90% and 95% z", math: "N(1.645) = 0.95,  N(1.96) = 0.975", note: "two-sided intervals",
                          checks: [{ fn: "normCdf", args: [1.645], shows: "N(1.645) = 0.95" },
                                   { fn: "normCdf", args: [1.96], shows: "N(1.96) = 0.975" }] },
                        { name: "99% z", math: "N(2.326) = 0.99,  N(2.576) = 0.995", note: "one-sided and two-sided",
                          checks: [{ fn: "normCdf", args: [2.326], shows: "N(2.326) = 0.99" },
                                   { fn: "normCdf", args: [2.576], shows: "N(2.576) = 0.995" }] },
                        { name: "Peak density", math: "φ(0) = 1/√(2π) ≈ 0.3989", note: "the 0.4 in at-the-money prices",
                          checks: [{ fn: "normPdf", args: [0], shows: "0.3989" }] },
                        { name: "Mean absolute value", math: "E|Z| = √(2/π) ≈ 0.798", note: "the larger of two averages 1/√π ≈ 0.564",
                          checks: [{ fn: "meanAbsNormal", args: [], shows: "0.798" }, { fn: "meanMaxNormals", args: [], shows: "0.564" }] }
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
                        { name: "Sample variance", math: ["s² = ", ["1", "n − 1"], " ∑(X_{i} − X̄)²"], note: "n − 1 makes it unbiased" },
                        { name: "Standard error", math: "SE(X̄) = s/√n", note: "copying every row cuts it by √2, falsely" },
                        { name: "Confidence interval", math: "X̄ ± 1.96 s/√n", note: "2.576 for 99%; t when n is small" },
                        { name: "One-sample t", math: ["t = ", ["X̄ − μ_{0}", "s/√n"]], note: "n − 1 degrees of freedom" },
                        { name: "Welch’s t", math: ["t = ", ["X̄_{1} − X̄_{2}", "√(s_{1}²/n_{1} + s_{2}²/n_{2})"]], note: "for unequal variances" },
                        { name: "Sample size", math: "n = ((z_{α/2} + z_{β})σ/δ)²", note: "to detect a shift δ two-sided; twice that per group for two" },
                        { name: "Errors and power", math: "α = P(reject | H_{0}),  1 − β = P(reject | H_{1})", note: "β is the type II error" },
                        { name: "Multiple testing", math: "α/m", note: "Bonferroni, per test; or Benjamini–Hochberg for the false share" },
                        { name: "Inverse variance", math: "weights ∝ 1/σ_{i}²", note: "best mix of independent readings; then 1/σ² = ∑ 1/σᵢ²" },
                        { name: "Chi-squared test", math: "χ² = ∑ (O − E)²/E", note: "one fewer degree of freedom than categories: 5 for a die" },
                        { name: "Maximum likelihood", math: "θ̂ = argmax ∑ log f(x_{i}; θ)", note: "Var(θ̂) ≈ 1/(n I(θ)), I the Fisher information" }
                    ]
                },
                {
                    title: "Linear regression",
                    items: [
                        { name: "OLS", math: "β̂ = (X^{⊤}X)^{−1}X^{⊤}y", note: "minimises ‖y − Xβ‖²" },
                        { name: "Hat matrix", math: "H = X(X^{⊤}X)^{−1}X^{⊤},  H² = H", note: "fitted values Hy" },
                        { name: "OLS variance", math: "Var(β̂) = σ²(X^{⊤}X)^{−1}", note: "σ² by RSS/(n − p − 1), p regressors and an intercept" },
                        { name: "Simple regression", math: ["β̂ = ", ["Cov(x, y)", "Var(x)"], " = ρ ", ["s_{y}", "s_{x}"]], note: "intercept ȳ − β̂x̄" },
                        { name: "R²", math: "R² = 1 − RSS/TSS", note: "ρ² with one regressor" },
                        { name: "Adjusted R²", math: "1 − (1 − R²)(n − 1)/(n − p − 1)", note: "charges for every regressor" },
                        { name: "t of a slope", math: ["t = β̂/SE(β̂) = r ", ["√(n − 2)", "√(1 − r²)"]], note: "the last with one regressor; the n needed grows like 1/r²" },
                        { name: "Variance inflation", math: "1/(1 − R_{j}²)", note: "the factor on Var(β̂ⱼ), with Rⱼ² from input j on the others" },
                        { name: "Robust errors", math: "β̂ unbiased, SE wrong", note: "White if uneven, Newey–West if autocorrelated" },
                        { name: "Omitted variable", math: "β̂_{1} → β_{1} + β_{2} Cov(x_{1}, x_{2})/Var(x_{1})", note: "bias from leaving out x₂" },
                        { name: "Errors in variables", math: "β̂ → β Var(x)/(Var(x) + σ_{u}²)", note: "shrinks the slope towards 0" },
                        { name: "Reverse regression", math: "b_{y|x} · b_{x|y} = ρ²", note: "the two slopes are not reciprocals" },
                        { name: "Gauss–Markov", math: "OLS is BLUE", note: "errors with mean 0, equal variance, no correlation" }
                    ]
                },
                {
                    title: "Machine learning",
                    items: [
                        { name: "Bias–variance", math: "E[(y − ŷ)²] = Bias² + Var + σ²", note: "" },
                        { name: "L2 and L1 loss", math: "squared → mean,  absolute → median", note: "a tilted absolute loss gives a quantile" },
                        { name: "Ridge", math: "β̂ = (X^{⊤}X + λI)^{−1}X^{⊤}y", note: "a normal prior on β; shrinks weak directions most" },
                        { name: "Lasso", math: "min ‖y − Xβ‖² + λ‖β‖_{1}", note: "a Laplace prior; sets some coefficients to exactly 0" },
                        { name: "Soft thresholding", math: "sign(b)(|b| − λ/2)^{+}", note: "the lasso from least squares b, if X⊤X = I" },
                        { name: "Bagging", math: "Var falls", note: "average deep trees grown on resampled rows, as forests do" },
                        { name: "Boosting", math: "Bias falls", note: "fit small trees in turn to what is left" },
                        { name: "Logistic regression", math: ["P(y = 1 | x) = ", ["1", "1 + e^{−β·x}"]], note: "log-odds linear in x" },
                        { name: "Cross-entropy", math: "−∑ [y log p + (1 − y) log(1 − p)]", note: "log loss, what logistic regression minimises" },
                        { name: "PCA", math: "λ_{k} / ∑ λ_{j}", note: "variance share of the k-th eigenvector of the covariance" },
                        { name: "Precision, recall", math: "TP/(TP + FP),  TP/(TP + FN)", note: "F1 is their harmonic mean" },
                        { name: "Purged validation", math: "train | gap | test", note: "split by time and purge the overlap, or the future leaks in" }
                    ]
                },
                {
                    title: "Time series",
                    items: [
                        { name: "AR(1)", math: "x_{t} = φx_{t−1} + ε_{t}", note: "stationary when |φ| < 1" },
                        { name: "AR(1) moments", math: "Var(x) = σ²/(1 − φ²),  ρ_{k} = φ^{k}", note: "" },
                        { name: "Half-life", math: [["ln 2", "−ln φ"]], note: "of mean reversion, 0 < φ < 1: 6.58 periods at φ = 0.9",
                          checks: [{ fn: "halfLife", args: [0.9], shows: "6.58" }] },
                        { name: "MA(1)", math: "x_{t} = ε_{t} + θε_{t−1},  ρ_{1} = θ/(1 + θ²)", note: "no autocorrelation past lag 1" },
                        { name: "ACF and PACF", math: "AR(p): PACF ends at p;  MA(q): ACF ends at q", note: "" },
                        { name: "Dickey–Fuller", math: "Δx_{t} = γx_{t−1} + ∑ δ_{i}Δx_{t−i} + ε_{t}", note: "augmented Dickey–Fuller: γ = 0 is a unit root" },
                        { name: "GARCH(1, 1)", math: "σ_{t}² = ω + αε_{t−1}² + βσ_{t−1}²", note: "long run ω/(1 − α − β), needs α + β < 1" },
                        { name: "EWMA", math: "σ_{t}² = λσ_{t−1}² + (1 − λ)r_{t−1}²", note: "RiskMetrics uses λ = 0.94 for daily data" },
                        { name: "Ljung–Box", math: "Q = n(n + 2) ∑_{k≤h} ρ̂_{k}²/(n − k)", note: "left-over autocorrelation: χ², h − fitted parameters degrees of freedom" },
                        { name: "Cointegration", math: "x_{t} − βy_{t} stationary", note: "two random walks with a mean-reverting spread" },
                        { name: "Variance ratio", math: "Var(r_{t} + … + r_{t−q+1}) / q Var(r_{t})", note: "1 for a random walk, below 1 for mean reversion" }
                    ]
                },
                {
                    title: "Portfolio and risk",
                    items: [
                        { name: "Mean and variance", math: "μ_{p} = w^{⊤}μ,  σ_{p}² = w^{⊤}Σw", note: "Σ the covariance" },
                        { name: "Minimum variance", math: ["w = ", ["Σ^{−1}𝟏", "𝟏^{⊤}Σ^{−1}𝟏"]], note: "𝟏 is a vector of ones" },
                        { name: "Two assets", math: ["w_{1} = ", ["σ_{2}² − ρσ_{1}σ_{2}", "σ_{1}² + σ_{2}² − 2ρσ_{1}σ_{2}"]], note: "" },
                        { name: "Tangency portfolio", math: "w ∝ Σ^{−1}(μ − r_{f})", note: "the best Sharpe ratio of any mix" },
                        { name: "Diversification", math: "σ_{p}² = σ²(ρ̄ + (1 − ρ̄)/n)", note: "n equal weights: the average correlation is the floor" },
                        { name: "CAPM", math: "E[r_{i}] − r_{f} = β_{i}(E[r_{m}] − r_{f})", note: "β = Cov(asset, market)/Var(market); alpha is what it misses" },
                        { name: "Sharpe ratio", math: "SR = (μ − r_{f})/σ", note: "daily × √252: 0.1 a day is 1.59 a year",
                          checks: [{ fn: "annualSharpe", args: [0.1], shows: "1.59 a year" }] },
                        { name: "Sharpe t-statistic", math: "t ≈ SR √years", note: "a Sharpe of 1 needs 4 years for t = 2",
                          checks: [{ fn: "sharpeT", args: [1, 4], shows: "t = 2" }] },
                        { name: "Fundamental law", math: "IR ≈ IC √breadth", note: "IC 0.05 on 400 bets a year gives IR 1",
                          checks: [{ fn: "fundamentalLaw", args: [0.05, 400], shows: "IR 1" }] },
                        { name: "VaR and ES", math: "zσ − μ,  σφ(z)/(1 − N(z)) − μ", note: "normal losses; at 99%, z = 2.33 and ES is 2.67σ",
                          checks: [{ fn: "normQuantile", args: [0.99], shows: "z = 2.33" }, { fn: "normalES", args: [0.99], shows: "2.67σ" }] },
                        { name: "√T scaling", math: "σ_{T} = σ√T", note: "for independent returns only" },
                        { name: "Log returns", math: "ln(1 + r) ≈ r − ½r²", note: "add over time; simple returns add across assets" }
                    ]
                },
                {
                    title: "Matrices and calculus",
                    items: [
                        { name: "Trace, determinant", math: "tr A = ∑ λ_{i},  det A = ∏ λ_{i}", note: "a symmetric A = QΛQ⊤" },
                        { name: "Rayleigh quotient", math: "max_{‖x‖=1} x^{⊤}Ax = λ_{1}", note: "A symmetric, x its eigenvector" },
                        { name: "Positive semidefinite", math: "x^{⊤}Ax ≥ 0 for all x", note: "no negative eigenvalue, like every covariance" },
                        { name: "Equicorrelation", math: "1 + (n − 1)ρ,  1 − ρ", note: "eigenvalues, the second n − 1 times; so ρ ≥ −1/(n − 1)" },
                        { name: "Correlation bound", math: "ρ_{13} ≥ ρ_{12}ρ_{23} − √((1 − ρ_{12}²)(1 − ρ_{23}²))",
                          note: "0.9 and 0.9 force at least 0.62",
                          checks: [{ fn: "corrFloor", args: [0.9, 0.9], shows: "0.62" }] },
                        { name: "Cholesky", math: "Σ = LL^{⊤},  X = LZ", note: "correlates independent Z; for two, X₂ = ρZ₁ + √(1 − ρ²)Z₂" },
                        { name: "2 × 2 inverse", math: [{m: [["a", "b"], ["c", "d"]]}, "^{−1} = ", ["1", "ad − bc"], {m: [["d", "−b"], ["−c", "a"]]}], note: "" },
                        { name: "2 × 2 eigenvalues", math: ["λ = ", ["tr ± √(tr² − 4 det)", "2"]], note: "" },
                        { name: "Matrix calculus", math: "∂(a^{⊤}x)/∂x = a,  ∂(x^{⊤}Ax)/∂x = (A + A^{⊤})x", note: "" },
                        { name: "Gradient, Newton", math: "x ← x − η∇f,  x ← x − H^{−1}∇f", note: "many cheap steps, or few dear ones" },
                        { name: "Lagrange multipliers", math: "∇f = λ∇g", note: "best f subject to g = 0" },
                        { name: "Taylor series", math: "f(x + h) ≈ f(x) + f′(x)h + ½f″(x)h²", note: "" }
                    ]
                }
            ]
        },
        {
            title: "Options & stochastic",
            blocks: [
                {
                    title: "Payoffs at expiry",
                    head: ["Long", "Pays", "Breaks even at"],
                    prose: [0],
                    rows: [
                        ["call", "(S − K)^{+}", "K + C"],
                        ["put", "(K − S)^{+}", "K − P"],
                        ["straddle", "|S − K|", "K ± (C + P)"],
                        ["call spread", "0 to K_{2} − K_{1}", "K_{1} + cost"],
                        ["butterfly", "peak h at K", "K ± (h − cost)"]
                    ],
                    items: [
                        { name: "Discrete payoff", math: "E = ∑ p_{i}(S_{i} − K)^{+}", note: "chance of exercise × mean gain when exercised" }
                    ]
                },
                {
                    title: "Prices without a model",
                    items: [
                        { name: "Forward price", math: "F = Se^{(r−q)T}", note: "buy now and carry; long call, short put at K is one" },
                        { name: "Call bounds", math: "(Se^{−qT} − Ke^{−rT})^{+} ≤ C ≤ Se^{−qT}", note: "without dividends an American call is never exercised early" },
                        { name: "Call spread", math: "0 ≤ C(K_{1}) − C(K_{2}) ≤ (K_{2} − K_{1})e^{−rT}", note: "a tight one, over its width, is a digital" },
                        { name: "Butterfly", math: "C(K − h) − 2C(K) + C(K + h) ≥ 0", note: "convex in strike; over h², the discounted density" },
                        { name: "Box spread", math: "(K_{2} − K_{1})e^{−rT}", note: "call spread plus put spread: a loan" },
                        { name: "ATM straddle", math: "C + P ≈ 0.8 Sσ√T", note: "at the money: the expected move" },
                        { name: "Forward variance", math: [["σ_{2}²T_{2} − σ_{1}²T_{1}", "T_{2} − T_{1}"]], note: "between two expiries" }
                    ]
                },
                {
                    title: "Black–Scholes",
                    items: [
                        { name: "Notation", math: "S, K, T, r, q, σ", note: "spot, strike, years to expiry, rate, dividend yield, volatility" },
                        { name: "Call", math: "C = Se^{−qT}N(d_{1}) − Ke^{−rT}N(d_{2})", note: "N is the standard normal CDF, φ its density" },
                        { name: "Put", math: "P = Ke^{−rT}N(−d_{2}) − Se^{−qT}N(−d_{1})", note: "" },
                        { name: "d₁ and d₂", math: ["d_{1} = ", ["ln(S/K) + (r − q + ½σ²)T", "σ√T"], ",  d_{2} = d_{1} − σ√T"],
                          note: "N(d₂) is the risk-neutral chance of expiring in the money" },
                        { name: "Put–call parity", math: "C − P = Se^{−qT} − Ke^{−rT}", note: "from the payoffs alone" },
                        { name: "Black-76", math: "C = e^{−rT}[F N(d_{1}) − K N(d_{2})]", note: "on a forward F, with ln(F/K) + ½σ²T in d₁" },
                        { name: "Digital options", math: "e^{−rT}N(d_{2}),  Se^{−qT}N(d_{1})", note: "a call paying 1, and one paying the share" },
                        { name: "ATM approximation", math: "C ≈ P ≈ 0.4 Sσ√T", note: "r = q = 0: S = 100, σ = 20%, T = 1 gives 8.0 against 7.97 exact",
                          checks: [{ fn: "call", args: [100, 100, 0, 0, 0.2, 1], shows: "7.97" }] },
                        { name: "Worked example", math: "S = K = 100,  r = 5%,  σ = 20%,  T = 1", note: "C = 10.45 and P = 5.57, no dividends",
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
                        ["ρ = ∂V/∂r", "KT e^{−rT}N(d_{2})", "−KT e^{−rT}N(−d_{2})", "+ / −"],
                        ["Θ = ∂V/∂t", "−½σ²S²Γ", "same", "−"]
                    ],
                    items: [
                        { name: "Theta", math: "shown for r = q = 0", note: "each day costs what the move is expected to earn" }
                    ]
                },
                {
                    title: "Greeks of positions",
                    head: ["Long", "Delta", "Gamma", "Vega", "Theta"],
                    prose: [0],
                    rows: [
                        ["call", "+", "+", "+", "−"],
                        ["put", "−", "+", "+", "−"],
                        ["straddle at the money", "0", "+", "+", "−"],
                        ["butterfly, spot at the middle", "0", "−", "−", "+"],
                        ["calendar at the money", "0", "−", "+", "+"],
                        ["call spread, spot halfway", "+", "0", "0", "0"]
                    ],
                    items: [
                        { name: "Near expiry", math: "Γ and Θ peak at the money", note: "vega too, but it grows with √T" }
                    ]
                },
                {
                    title: "Hedging",
                    items: [
                        { name: "Vega and gamma", math: "ν = σTS²Γ", note: "one exposure in two units" },
                        { name: "Call and put deltas", math: "Δ_{call} − Δ_{put} = e^{−qT}", note: "same strike and expiry; gamma and vega match" },
                        { name: "Gamma P&L", math: "½ΓS²[(δS/S)² − σ²δt]", note: "over δt at implied σ: long gamma earns when moves beat it" },
                        { name: "Rule of 16", math: "σ_{day} ≈ σ/16", note: "16% a year is about 1% a day, as √252 ≈ 15.87",
                          checks: [{ fn: "sqrt", args: [252], shows: "15.87" }] },
                        { name: "Brenner–Subrahmanyam", math: "σ ≈ 2.5 C/(S√T)", note: "implied volatility from an at-the-money-forward price" }
                    ]
                },
                {
                    title: "Binomial tree",
                    items: [
                        { name: "CRR steps", math: "u = e^{σ√δt},  d = 1/u", note: "Cox–Ross–Rubinstein up and down factors" },
                        { name: "Risk-neutral p", math: ["p = ", ["e^{(r−q)δt} − d", "u − d"]], note: "so the share grows at r − q on average" },
                        { name: "Backward induction", math: "V = e^{−rδt}[pV_{u} + (1 − p)V_{d}]", note: "American: the larger of this and exercising" },
                        { name: "Replicating delta", math: ["Δ = e^{−qδt}", ["V_{u} − V_{d}", "S_{u} − S_{d}"]], note: "the shares that replicate it over one step" }
                    ]
                },
                {
                    title: "Brownian motion and Itô",
                    items: [
                        { name: "Increments", math: "W_{t} − W_{s} ∼ N(0, t − s)", note: "independent, from W₀ = 0" },
                        { name: "Martingales", math: "W_{t},  W_{t}² − t,  e^{θW − θ²t/2}", note: "" },
                        { name: "Itô multiplication", math: "(dW)² = dt,  dW dt = (dt)² = 0", note: "" },
                        { name: "Itô’s lemma", math: "df = (f_{t} + μf_{x} + ½σ²f_{xx})dt + σf_{x} dW", note: "for dX = μ dt + σ dW" },
                        { name: "Itô product rule", math: "d(XY) = X dY + Y dX + dX dY", note: "" },
                        { name: "Itô isometry", math: "E[(∫ H dW)²] = E[∫ H² dt]", note: "the integral itself has mean 0" },
                        { name: "Reflection principle", math: "P(max_{s≤t} W_{s} ≥ a) = 2P(W_{t} ≥ a)", note: "a > 0" },
                        { name: "Two-sided exit", math: ["P(hit b before −a) = ", ["a", "a + b"]], note: "from 0; it takes ab on average" }
                    ]
                },
                {
                    title: "Models",
                    items: [
                        { name: "Geometric BM", math: "dS = μS dt + σS dW", note: "a share price" },
                        { name: "GBM solution", math: "S_{t} = S_{0} exp((μ − ½σ²)t + σW_{t})", note: "the mean grows at μ, the median at μ − ½σ²" },
                        { name: "Ornstein–Uhlenbeck", math: "dX = κ(μ − X)dt + σ dW", note: "mean reversion; half-life ln 2/κ" },
                        { name: "OU distribution", math: "X_{t} ∼ N(μ + (X_{0} − μ)e^{−κt},  σ²(1 − e^{−2κt})/(2κ))", note: "long-run variance σ²/(2κ)" },
                        { name: "Girsanov", math: "dW^{Q} = dW + θ dt", note: "shifts the drift, keeps σ; for stocks θ = (μ − r + q)/σ" },
                        { name: "Risk-neutral pricing", math: "V_{0} = e^{−rT} E^{Q}[payoff]", note: "under Q the stock drifts at r − q" },
                        { name: "Black–Scholes PDE", math: "Θ + (r − q)SΔ + ½σ²S²Γ = rV", note: "in Greeks; Feynman–Kac solves it by the expectation above" }
                    ]
                }
            ]
        }
    ]
}
