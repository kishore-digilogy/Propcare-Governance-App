import 'package:equatable/equatable.dart';

class IndustryTypeModel extends Equatable {
  final String id;
  final String name;
  final bool active;

  const IndustryTypeModel({
    required this.id,
    required this.name,
    this.active = true,
  });

  factory IndustryTypeModel.fromJson(Map<String, dynamic> json) {
    return IndustryTypeModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      active: json['active'] != false,
    );
  }

  @override
  List<Object?> get props => [id, name, active];
}
