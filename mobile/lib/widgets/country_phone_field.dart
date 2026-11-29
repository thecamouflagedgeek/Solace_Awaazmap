import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';

class Country {
  const Country(this.name, this.iso, this.dial);
  final String name;
  final String iso;
  final String dial; // digits only, no '+'

  String get flag =>
      String.fromCharCodes(iso.codeUnits.map((c) => 0x1F1E6 + c - 65));
}

/// India (default) and the United States first, so they win a shared dial
/// code; the rest are alphabetical.
const countries = <Country>[
  Country('India', 'IN', '91'),
  Country('United States', 'US', '1'),
  Country('Afghanistan', 'AF', '93'),
  Country('Australia', 'AU', '61'),
  Country('Bahrain', 'BH', '973'),
  Country('Bangladesh', 'BD', '880'),
  Country('Bhutan', 'BT', '975'),
  Country('Brazil', 'BR', '55'),
  Country('Canada', 'CA', '1'),
  Country('China', 'CN', '86'),
  Country('Egypt', 'EG', '20'),
  Country('France', 'FR', '33'),
  Country('Germany', 'DE', '49'),
  Country('Hong Kong', 'HK', '852'),
  Country('Indonesia', 'ID', '62'),
  Country('Ireland', 'IE', '353'),
  Country('Israel', 'IL', '972'),
  Country('Italy', 'IT', '39'),
  Country('Japan', 'JP', '81'),
  Country('Kenya', 'KE', '254'),
  Country('Kuwait', 'KW', '965'),
  Country('Malaysia', 'MY', '60'),
  Country('Maldives', 'MV', '960'),
  Country('Mexico', 'MX', '52'),
  Country('Myanmar', 'MM', '95'),
  Country('Nepal', 'NP', '977'),
  Country('Netherlands', 'NL', '31'),
  Country('New Zealand', 'NZ', '64'),
  Country('Nigeria', 'NG', '234'),
  Country('Norway', 'NO', '47'),
  Country('Oman', 'OM', '968'),
  Country('Pakistan', 'PK', '92'),
  Country('Philippines', 'PH', '63'),
  Country('Qatar', 'QA', '974'),
  Country('Russia', 'RU', '7'),
  Country('Saudi Arabia', 'SA', '966'),
  Country('Singapore', 'SG', '65'),
  Country('South Africa', 'ZA', '27'),
  Country('South Korea', 'KR', '82'),
  Country('Spain', 'ES', '34'),
  Country('Sri Lanka', 'LK', '94'),
  Country('Sweden', 'SE', '46'),
  Country('Switzerland', 'CH', '41'),
  Country('Thailand', 'TH', '66'),
  Country('Turkey', 'TR', '90'),
  Country('United Arab Emirates', 'AE', '971'),
  Country('United Kingdom', 'GB', '44'),
  Country('Vietnam', 'VN', '84'),
];

/// Splits a stored international phone value into a country and national number.
(Country, String) splitPhone(String? value) {
  final text = (value ?? '').trim();
  if (text.startsWith('+')) {
    final byLength = [...countries]
      ..sort((a, b) => b.dial.length.compareTo(a.dial.length));
    for (final country in byLength) {
      if (text.startsWith('+${country.dial}')) {
        // Prefer the first-listed country sharing a dial code (India, US).
        final first = countries.firstWhere((c) => c.dial == country.dial);
        return (first, text.substring(1 + country.dial.length));
      }
    }
  }
  return (countries.first, text.replaceAll(RegExp(r'\D'), ''));
}

/// Country picker plus number box. The controller always holds the full
/// international value (plus sign, country code, digits; empty when no digits),
/// so callers and the API see exactly the format they did before.
class CountryPhoneField extends StatefulWidget {
  const CountryPhoneField({
    required this.controller,
    required this.label,
    required this.validate,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validate;

  @override
  State<CountryPhoneField> createState() => _CountryPhoneFieldState();
}

class _CountryPhoneFieldState extends State<CountryPhoneField> {
  late Country country;
  late final TextEditingController digits;

  @override
  void initState() {
    super.initState();
    final (c, number) = splitPhone(widget.controller.text);
    country = c;
    digits = TextEditingController(text: number);
  }

  @override
  void dispose() {
    digits.dispose();
    super.dispose();
  }

  void sync() => widget.controller.text = digits.text.isEmpty
      ? ''
      : '+${country.dial}${digits.text}';

  Future<void> pick() async {
    final l = AppLocalizations.of(context)!;
    final chosen = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _CountrySheet(
        title: l.accountCountryCode,
        searchLabel: l.accountSearchCountry,
        selected: country,
      ),
    );
    if (chosen != null) {
      setState(() => country = chosen);
      sync();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 148,
            child: Semantics(
              button: true,
              label:
                  '${l.accountCountryCode}: ${country.name} +${country.dial}',
              child: ExcludeSemantics(
                child: InkWell(
                  key: const Key('country-code-button'),
                  onTap: pick,
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: l.accountCountryCode,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${country.flag} +${country.dial}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: digits,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15 - country.dial.length),
              ],
              decoration: InputDecoration(labelText: widget.label),
              onChanged: (_) => sync(),
              validator: (_) {
                sync();
                return widget.validate(widget.controller.text);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({
    required this.title,
    required this.searchLabel,
    required this.selected,
  });

  final String title;
  final String searchLabel;
  final Country selected;

  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final shown = countries
        .where(
          (c) =>
              q.isEmpty ||
              c.name.toLowerCase().contains(q) ||
              c.dial.contains(q.replaceAll('+', '')),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                autofocus: false,
                decoration: InputDecoration(
                  labelText: widget.searchLabel,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => query = value),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) {
                  final c = shown[index];
                  return ListTile(
                    leading: Text(c.flag, style: const TextStyle(fontSize: 24)),
                    title: Text(c.name),
                    trailing: Text('+${c.dial}'),
                    selected: c.iso == widget.selected.iso,
                    onTap: () => Navigator.pop(context, c),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
