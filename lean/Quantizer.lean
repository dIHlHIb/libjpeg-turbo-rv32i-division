/-!
# The scalar 8-bit quantizer of libjpeg-turbo 3.2.2 and its replacement

Machine words are natural numbers. Every place where the C code can lose bits
is written as an explicit remainder: `% 2^16` for the `UINT16` divisor,
`% 2^32` for `DCTELEM`/`UDCTELEM` and `% 2^64` for `UDCTELEM2`.
The scalar build has a 32-bit `DCTELEM`.
-/
namespace Rv32Jpeg

/-- Table entry made by `compute_reciprocal`: reciprocal, correction and the
total right shift `shift + 32`. -/
structure Entry where
  recip : Nat
  corr  : Nat
  total : Nat

/-- `compute_reciprocal` in libjpeg-turbo 3.2.2. `flss(d) - 1` is the index of
the highest set bit, `Nat.log2 d`. -/
def computeReciprocal (d : Nat) : Entry :=
  if d ≤ 1 then ⟨1, 0, 0⟩
  else
    let r := 32 + Nat.log2 d
    let fq := 2 ^ r / d
    let fr := 2 ^ r % d
    let c := d / 2
    if fr = 0 then ⟨fq / 2 % 2 ^ 32, c, r - 1⟩
    else if fr ≤ d / 2 then ⟨fq % 2 ^ 32, c + 1, r⟩
    else ⟨(fq + 1) % 2 ^ 32, c, r⟩

/-- The magnitude computed by the stock `quantize` for input magnitude `n`. -/
def stockMagnitude (d n : Nat) : Nat :=
  let e := computeReciprocal d
  ((n + e.corr) % 2 ^ 32 * e.recip) % 2 ^ 64 / 2 ^ e.total % 2 ^ 32

/-- The divisor stored by the patch: `divisor ? divisor : 1`. -/
def storedDivisor (d : Nat) : Nat := if d = 0 then 1 else d

/-- The loop `while (a >= d) { q++; a -= d; }`. The result is `none` if the
loop has not stopped after `fuel` tests. -/
def subtractLoop (d : Nat) : (fuel a q : Nat) → Option Nat
  | 0, _, _ => none
  | fuel + 1, a, q =>
    if d ≤ a then subtractLoop d fuel (a - d) ((q + 1) % 2 ^ 32) else some q

/-- Mode 1 of the patch: one guarded division. -/
def divideMagnitude (d n : Nat) : Nat :=
  let a := (n + d / 2) % 2 ^ 32
  if d ≤ a then a / d else 0

/-- Mode 2 of the patch: subtraction for quotients below eight. -/
def patchedMagnitude (d n : Nat) : Option Nat :=
  let a := (n + d / 2) % 2 ^ 32
  if a < d then some 0
  else if a < 8 * d % 2 ^ 32 then subtractLoop d 8 (a - d) 1
  else some (a / d)

/-! ## Division by a reciprocal is exact -/

theorem pow_two_of_dvd : ∀ (k d : Nat), d ∣ 2 ^ k → ∃ j, d = 2 ^ j
  | 0, d, h => ⟨0, by simpa using h⟩
  | k + 1, d, h => by
    rcases Nat.mod_two_eq_zero_or_one d with h0 | h1
    · have hd : d = 2 * (d / 2) := by omega
      have h' : d / 2 ∣ 2 ^ k := by
        rw [hd, Nat.pow_succ, Nat.mul_comm (2 ^ k) 2] at h
        exact Nat.dvd_of_mul_dvd_mul_left (by decide) h
      obtain ⟨j, hj⟩ := pow_two_of_dvd k _ h'
      exact ⟨j + 1, by rw [hd, hj, Nat.pow_succ, Nat.mul_comm]⟩
    · obtain ⟨c, hc⟩ := h
      have hpar : d * c % 2 = 0 := by rw [← hc, Nat.pow_succ]; omega
      have hc2 : c = 2 * (c / 2) := by
        rw [Nat.mul_mod, h1, Nat.one_mul, Nat.mod_mod] at hpar
        omega
      apply pow_two_of_dvd k d
      refine ⟨c / 2, ?_⟩
      rw [hc2, Nat.pow_succ, Nat.mul_left_comm, Nat.mul_comm] at hc
      exact Nat.eq_of_mul_eq_mul_left (by decide) hc

/-- The one inequality behind all cases: a product in the right window has
the wanted quotient. -/
theorem div_of_window {x R q : Nat} (lo : q * R ≤ x) (hi : x < (q + 1) * R) :
    x / R = q := by
  have hR : 0 < R := by
    rcases Nat.eq_zero_or_pos R with h | h
    · subst h; simp at hi
    · exact h
  exact Nat.le_antisymm (Nat.le_of_lt_succ ((Nat.div_lt_iff_lt_mul hR).2 hi))
    ((Nat.le_div_iff_mul_le hR).2 lo)

/-- Reciprocal rounded down, with the numerator increased by one. -/
theorem round_down {W d R f e m : Nat} (hd : 0 < d) (hf : f * d + e = R)
    (h0 : 0 < e) (he : e * W ≤ R) (hm : m + 1 ≤ W) :
    (m + 1) * f / R = m / d := by
  have hdiv := Nat.div_add_mod m d
  have hmod := Nat.mod_lt m hd
  generalize m / d = q at *
  generalize m % d = s at *
  have key : (m + 1) * f * d + (m + 1) * e = (m + 1) * R := by
    rw [← hf, Nat.mul_add, Nat.mul_assoc]
  have small : (m + 1) * e ≤ R := by
    calc (m + 1) * e ≤ W * e := Nat.mul_le_mul_right e hm
      _ = e * W := Nat.mul_comm _ _
      _ ≤ R := he
  have pos : 0 < (m + 1) * e := Nat.mul_pos (Nat.succ_pos m) h0
  have expand : (m + 1) * R = q * R * d + s * R + R := by
    rw [← hdiv, Nat.add_mul, Nat.add_mul, Nat.one_mul, Nat.mul_comm d q,
      Nat.mul_right_comm]
  have hs : (s + 1) * R ≤ d * R := Nat.mul_le_mul_right R hmod
  rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm d R] at hs
  apply div_of_window
  · apply Nat.le_of_mul_le_mul_right _ hd
    omega
  · apply Nat.lt_of_mul_lt_mul_right (a := d)
    have goal : (q + 1) * R * d = q * R * d + R * d := by
      rw [Nat.add_mul, Nat.one_mul, Nat.add_mul]
    rw [goal]
    omega

/-- Reciprocal rounded up, with the numerator unchanged. -/
theorem round_up {W d R f e m : Nat} (hd : 0 < d) (hf : f * d = R + e)
    (he : e * W ≤ R) (hm : m < W) (hR : 0 < R) : m * f / R = m / d := by
  have hdiv := Nat.div_add_mod m d
  have hmod := Nat.mod_lt m hd
  generalize m / d = q at *
  generalize m % d = s at *
  have key : m * f * d = m * R + m * e := by
    rw [Nat.mul_assoc, hf, Nat.mul_add]
  have small : m * e < R := by
    rcases Nat.eq_zero_or_pos e with h | h
    · subst h; simpa using hR
    · calc m * e < W * e := Nat.mul_lt_mul_of_pos_right hm h
        _ = e * W := Nat.mul_comm _ _
        _ ≤ R := he
  have expand : m * R = q * R * d + s * R := by
    rw [← hdiv, Nat.add_mul, Nat.mul_comm d q, Nat.mul_right_comm]
  have hs : (s + 1) * R ≤ d * R := Nat.mul_le_mul_right R hmod
  rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm d R] at hs
  apply div_of_window
  · apply Nat.le_of_mul_le_mul_right _ hd
    omega
  · apply Nat.lt_of_mul_lt_mul_right (a := d)
    have goal : (q + 1) * R * d = q * R * d + R * d := by
      rw [Nat.add_mul, Nat.one_mul, Nat.add_mul]
    rw [goal]
    omega

theorem mul_lt_word {a b : Nat} (ha : a < 2 ^ 32) (hb : b < 2 ^ 32) :
    a * b < 2 ^ 64 :=
  calc a * b < 2 ^ 32 * 2 ^ 32 := Nat.mul_lt_mul_of_lt_of_lt ha hb
    _ = 2 ^ 64 := by decide

/-- **Stock quantizer.** For every 16-bit divisor and every magnitude up to
`2^31` the reciprocal path, with all its word truncations, returns exactly the
quotient rounded half up. -/
theorem stock_exact {d n : Nat} (hd : 0 < d) (hd' : d < 2 ^ 16)
    (hn : n ≤ 2 ^ 31) : stockMagnitude d n = (n + d / 2) / d := by
  rcases Nat.lt_or_ge 1 d with h1 | h1
  case inr =>
    have : d = 1 := by omega
    subst this
    simp [stockMagnitude, computeReciprocal]
    omega
  have hlo : 2 ^ Nat.log2 d ≤ d := Nat.log2_self_le (by omega)
  have hhi : d < 2 ^ (Nat.log2 d + 1) := Nat.lt_log2_self
  rw [Nat.pow_succ] at hhi
  have hdm := Nat.div_add_mod (2 ^ (32 + Nat.log2 d)) d
  have hml := Nat.mod_lt (2 ^ (32 + Nat.log2 d)) hd
  have hR : 2 ^ (32 + Nat.log2 d) = 2 ^ 32 * 2 ^ Nat.log2 d := Nat.pow_add ..
  have hBpos : 0 < 2 ^ Nat.log2 d := Nat.two_pow_pos _
  have hqle : (n + d / 2) / d ≤ n + d / 2 := Nat.div_le_self _ _
  unfold stockMagnitude computeReciprocal
  rw [if_neg (by omega)]
  by_cases hz : 2 ^ (32 + Nat.log2 d) % d = 0
  · -- power of two
    obtain ⟨j, hj⟩ := pow_two_of_dvd _ _ (Nat.dvd_of_mod_eq_zero hz)
    have hb : Nat.log2 d = j := by rw [hj]; exact Nat.log2_two_pow
    have hfq : 2 ^ (32 + Nat.log2 d) / d = 2 ^ 32 := by
      rw [hR, hb, ← hj]; exact Nat.mul_div_cancel _ hd
    have ht : 32 + Nat.log2 d - 1 = 31 + j := by omega
    simp only [hz, if_true, hfq, ht]
    have e1 : (n + d / 2) % 2 ^ 32 = n + d / 2 := Nat.mod_eq_of_lt (by omega)
    have e2 : 2 ^ 32 / 2 % 2 ^ 32 = 2 ^ 31 := by decide
    have e3 : (n + d / 2) * 2 ^ 31 % 2 ^ 64 = (n + d / 2) * 2 ^ 31 :=
      Nat.mod_eq_of_lt (by omega)
    rw [e1, e2, e3, Nat.pow_add, Nat.mul_comm (n + d / 2),
      Nat.mul_div_mul_left _ _ (by decide), ← hj]
    exact Nat.mod_eq_of_lt (by omega)
  · generalize hB : 2 ^ Nat.log2 d = B at *
    generalize hRR : 2 ^ (32 + Nat.log2 d) = R at *
    generalize hq : R / d = f at *
    generalize he : R % d = e at *
    rw [Nat.mul_comm] at hdm
    have hfd : f < 2 ^ 32 := by
      apply Nat.lt_of_mul_lt_mul_right (a := d)
      have : 2 ^ 32 * B ≤ 2 ^ 32 * d := Nat.mul_le_mul_left _ hlo
      omega
    by_cases hc : e ≤ d / 2
    · simp only [he, hq, hz, if_false, hc, if_true, hRR]
      have e1 : (n + (d / 2 + 1)) % 2 ^ 32 = n + d / 2 + 1 := by omega
      have e2 : f % 2 ^ 32 = f := Nat.mod_eq_of_lt hfd
      have e3 : (n + d / 2 + 1) * f % 2 ^ 64 = (n + d / 2 + 1) * f :=
        Nat.mod_eq_of_lt (mul_lt_word (by omega) hfd)
      rw [e1, e2, e3, round_down (W := 2 ^ 32) hd hdm (by omega) (by omega) (by omega)]
      exact Nat.mod_eq_of_lt (by omega)
    · simp only [he, hq, hz, if_false, hc, hRR]
      have hne : d ≠ B := by
        intro h
        apply hz
        rw [← he, hR, ← h]
        exact Nat.mul_mod_left _ _
      have hup : (f + 1) * d = R + (d - e) := by
        rw [Nat.add_mul, Nat.one_mul]; omega
      have hf1 : f + 1 < 2 ^ 32 := by
        apply Nat.lt_of_mul_lt_mul_right (a := d)
        have : 2 ^ 32 * (B + 1) ≤ 2 ^ 32 * d := Nat.mul_le_mul_left _ (by omega)
        omega
      have e1 : (n + d / 2) % 2 ^ 32 = n + d / 2 := by omega
      have e2 : (f + 1) % 2 ^ 32 = f + 1 := Nat.mod_eq_of_lt hf1
      have e3 : (n + d / 2) * (f + 1) % 2 ^ 64 = (n + d / 2) * (f + 1) :=
        Nat.mod_eq_of_lt (mul_lt_word (by omega) hf1)
      rw [e1, e2, e3, round_up (W := 2 ^ 32) hd hup (by omega) (by omega) (by omega)]
      exact Nat.mod_eq_of_lt (by omega)

/-! ## The replacement -/

theorem divide_exact {d n : Nat} (hd' : d < 2 ^ 16) (hn : n ≤ 2 ^ 31) :
    divideMagnitude d n = (n + d / 2) / d := by
  have e1 : (n + d / 2) % 2 ^ 32 = n + d / 2 := Nat.mod_eq_of_lt (by omega)
  simp only [divideMagnitude, e1]
  split
  · rfl
  · exact (Nat.div_eq_of_lt (by omega)).symm

/-- The loop stops with the quotient if the fuel exceeds it. -/
theorem subtractLoop_exact {d : Nat} (hd : 0 < d) :
    ∀ (fuel a q : Nat), a < fuel * d → q + fuel < 2 ^ 32 →
      subtractLoop d fuel a q = some (q + a / d)
  | 0, a, q, h, _ => by simp at h
  | fuel + 1, a, q, h, hq => by
    unfold subtractLoop
    split
    case isTrue hle =>
      rw [Nat.add_mul, Nat.one_mul] at h
      have e : (q + 1) % 2 ^ 32 = q + 1 := Nat.mod_eq_of_lt (by omega)
      rw [e, subtractLoop_exact hd fuel (a - d) (q + 1) (by omega) (by omega),
        Nat.div_eq_sub_div hd hle]
      congr 1
      omega
    case isFalse hlt =>
      rw [Nat.div_eq_of_lt (by omega), Nat.add_zero]

theorem patched_exact {d n : Nat} (hd : 0 < d) (hd' : d < 2 ^ 16)
    (hn : n ≤ 2 ^ 31) : patchedMagnitude d n = some ((n + d / 2) / d) := by
  have e1 : (n + d / 2) % 2 ^ 32 = n + d / 2 := Nat.mod_eq_of_lt (by omega)
  have e2 : 8 * d % 2 ^ 32 = 8 * d := Nat.mod_eq_of_lt (by omega)
  simp only [patchedMagnitude, e1, e2]
  split
  · rw [Nat.div_eq_of_lt (by assumption)]
  · split
    · rw [subtractLoop_exact hd 8 _ _ (by omega) (by decide),
        Nat.div_eq_sub_div hd (by omega : d ≤ n + d / 2)]
      congr 1
      omega
    · rfl

/-! ## Signed coefficients and arbitrary table entries -/

/-- Sign handling shared by all versions: quantize the magnitude, restore the
sign, keep the low 16 bits (`JCOEF`). -/
def withSign (magnitude : Nat → Nat) (t : Int) : BitVec 16 :=
  if t < 0 then BitVec.ofInt 16 (-(magnitude t.natAbs : Int))
  else BitVec.ofInt 16 (magnitude t.natAbs)

/-- **Quantizer equivalence.** For every 16-bit value passed to
`compute_reciprocal`, including zero, and every 32-bit coefficient other than
`-2^31`, the stock code and both patched versions store the same `JCOEF`. In
mode 2 the subtraction loop stops after at most seven rounds. -/
theorem quantize_eq (d : Nat) (hd : d < 2 ^ 16) (t : Int)
    (hlo : -2 ^ 31 < t) (hhi : t < 2 ^ 31) :
    withSign (stockMagnitude d) t = withSign (divideMagnitude (storedDivisor d)) t ∧
    withSign (stockMagnitude d) t =
      withSign (fun n => (patchedMagnitude (storedDivisor d) n).getD 0) t ∧
    (patchedMagnitude (storedDivisor d) t.natAbs).isSome := by
  have hn : t.natAbs ≤ 2 ^ 31 := by omega
  have hs : 0 < storedDivisor d ∧ storedDivisor d < 2 ^ 16 := by
    unfold storedDivisor; split <;> omega
  have h0 : stockMagnitude d t.natAbs = stockMagnitude (storedDivisor d) t.natAbs := by
    unfold storedDivisor
    split
    · next h => subst h; rfl
    · rfl
  have h1 := stock_exact hs.1 hs.2 hn
  have h2 := divide_exact hs.2 hn
  have h3 := patched_exact hs.1 hs.2 hn
  simp [withSign, h0, h1, h2, h3]

/-- The quantization table entry `v` reaches `compute_reciprocal` as the low
16 bits of `8 v` in the accurate integer DCT mode. No entry is excluded. -/
theorem quantize_eq_islow (v : Nat) (t : Int) (hlo : -2 ^ 31 < t) (hhi : t < 2 ^ 31) :
    withSign (stockMagnitude (v <<< 3 % 2 ^ 16)) t =
      withSign (fun n =>
        (patchedMagnitude (storedDivisor (v <<< 3 % 2 ^ 16)) n).getD 0) t :=
  (quantize_eq _ (Nat.mod_lt _ (by decide)) t hlo hhi).2.1

end Rv32Jpeg
