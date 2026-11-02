import Toybox.Lang;

// Seeded pseudo-random generator for property tests (Req 10.4).
// Monkey C has no property-based testing library, so property tests drive
// their inputs from this LCG. The same seed always yields the same sequence,
// so a failing seed logged by a test can be replayed exactly.
//
// Linear congruential generator: s' = (s * 1103515245 + 12345) mod 2^31.
// The state is a Long so the multiply cannot overflow (s < 2^31 and the
// multiplier < 2^31, so the product stays below 2^62). Outputs are in
// [0, 2^31 - 1], which always fits in a (signed 32-bit) Number.
(:test)
class Prng {
    private var _s as Long;

    function initialize(seed as Number) {
        // Mask to 31 bits so negative seeds still give a non-negative state.
        _s = seed.toLong() & 0x7FFFFFFFl;
    }

    // Next raw value in [0, 2^31 - 1].
    function next() as Number {
        _s = (_s * 1103515245l + 12345l) % 2147483648l;
        return _s.toNumber();
    }

    // Uniform-ish integer in [lo, hi] inclusive. Requires lo <= hi.
    function intIn(lo as Number, hi as Number) as Number {
        return lo + next() % (hi - lo + 1);
    }

    function bool() as Boolean {
        return next() % 2 == 0;
    }

    // Random element of a non-empty array.
    function pick(a as Array) as Object? {
        return a[intIn(0, a.size() - 1)] as Object?;
    }
}
