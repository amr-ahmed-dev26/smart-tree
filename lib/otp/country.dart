class Country {
  const Country(
      this.name,
      this.code,
      this.dial,
      this.digits,
      this.hint,
      );

  final String name;
  final String code;
  final String dial;
  final int digits;
  final String hint;

  bool isValid(String national) => national.length == digits;
}

const kCountries = <Country>[
  Country('Egypt', 'EG', '+20', 10, '100 123 4567'),
  Country('United States', 'US', '+1', 10, '859 479 1235'),
  Country('Saudi Arabia', 'SA', '+966', 9, '501 234 567'),
  Country('United Arab Emirates', 'AE', '+971', 9, '501 234 567'),
  Country('United Kingdom', 'GB', '+44', 10, '7400 123456'),
];