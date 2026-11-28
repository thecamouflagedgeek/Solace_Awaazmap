class EmergencyContact {
  const EmergencyContact({
    this.id,
    required this.userId,
    required this.name,
    required this.phone,
  });

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        id: json['id'] as int?,
        userId: json['user_id'] as int,
        name: json['name'] as String,
        phone: json['phone'] as String,
      );

  final int? id;
  final int userId;
  final String name;
  final String phone;

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'name': name,
    'phone': phone,
  };
}
