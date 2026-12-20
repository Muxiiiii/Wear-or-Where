/** Convert Celsius to Fahrenheit. The database stores Celsius only. */
export function celsiusToFahrenheit(celsius: number): number {
  return (celsius * 9) / 5 + 32;
}

/** Convert Fahrenheit to Celsius. The database stores Celsius only. */
export function fahrenheitToCelsius(fahrenheit: number): number {
  return ((fahrenheit - 32) * 5) / 9;
}
