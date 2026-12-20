import { describe, expect, it } from "vitest";
import { celsiusToFahrenheit, fahrenheitToCelsius } from "./temperature";

describe("temperature units", () => {
  it("converts freezing and boiling points", () => {
    expect(celsiusToFahrenheit(0)).toBe(32);
    expect(celsiusToFahrenheit(100)).toBe(212);
    expect(fahrenheitToCelsius(32)).toBe(0);
    expect(fahrenheitToCelsius(212)).toBe(100);
  });

  it("round-trips typical wearing temperatures", () => {
    const celsius = 18.5;
    expect(fahrenheitToCelsius(celsiusToFahrenheit(celsius))).toBeCloseTo(
      celsius,
    );
  });
});
