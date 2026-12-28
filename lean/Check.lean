import Quantizer
import ShiftAdd
open Rv32Jpeg

/-- info: 'Rv32Jpeg.quantize_eq' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms quantize_eq
/-- info: 'Rv32Jpeg.quantize_eq_islow' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms quantize_eq_islow
/-- info: 'Rv32Jpeg.dispatch_eq' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in #print axioms dispatch_eq

-- The model computes: divisor 8 * 16, coefficient -1000.
/-- info: (-8, some 8) -/
#guard_msgs in #eval ((withSign (stockMagnitude 128) (-1000)).toInt, patchedMagnitude 128 1000)
