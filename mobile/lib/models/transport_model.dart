class TransportLeg {
  const TransportLeg({
    required this.mode,
    required this.from,
    required this.to,
    this.accessible,
  });

  factory TransportLeg.fromJson(Map<String, dynamic> json) => TransportLeg(
    mode: json['mode'] as String,
    from: json['from'] as String,
    to: json['to'] as String,
    accessible: json['accessible'] as bool?,
  );

  final String mode;
  final String from;
  final String to;
  final bool? accessible;

  Map<String, dynamic> toJson() => {
    'mode': mode,
    'from': from,
    'to': to,
    'accessible': accessible,
  };
}
