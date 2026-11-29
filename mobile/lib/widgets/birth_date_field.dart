import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';

final _wire = DateFormat('yyyy-MM-dd');

/// Tap to choose a date from a calendar. The controller holds yyyy-MM-dd,
/// the format the API expects.
class BirthDateField extends StatelessWidget {
  const BirthDateField({
    required this.controller,
    required this.label,
    super.key,
  });

  final TextEditingController controller;
  final String label;

  DateTime? get current {
    try {
      return _wire.parseStrict(controller.text.trim());
    } on FormatException {
      return null;
    }
  }

  Future<void> pick(BuildContext context) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final existing = current;
    final initial = existing != null && !existing.isAfter(today)
        ? existing
        : DateTime(today.year - 30, 1, 1);
    final chosen = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: today,
      helpText: label,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (chosen != null) controller.text = _wire.format(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        controller: controller,
        readOnly: true,
        onTap: () => pick(context),
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            tooltip: label,
            icon: const Icon(Icons.calendar_month),
            onPressed: () => pick(context),
          ),
        ),
        validator: (value) {
          final date = current;
          final now = DateTime.now();
          if (date != null &&
              date.year >= 1900 &&
              !date.isAfter(DateTime(now.year, now.month, now.day))) {
            return null;
          }
          return l.accountBirthRequired;
        },
      ),
    );
  }
}
