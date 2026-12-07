import 'package:flutter/material.dart';

enum FloorMaterialType {
  carpet,
  tiles,
  wood,
}

class FloorMaterial {
  final String name;
  final FloorMaterialType type;
  final Color primaryColor;
  final Color secondaryColor;
  final double price;

  const FloorMaterial({
    required this.name,
    required this.type,
    required this.primaryColor,
    required this.secondaryColor,
    required this.price,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'price': price,
      };

  factory FloorMaterial.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? 'default';
    final material = PredefinedMaterials.getMaterialByName(name);
    if (json.containsKey('price')) {
      final price = (json['price'] as num?)?.toDouble();
      if (price != null) {
        return material.copyWith(price: price);
      }
    }
    return material;
  }

  FloorMaterial copyWith({
    String? name,
    FloorMaterialType? type,
    Color? primaryColor,
    Color? secondaryColor,
    double? price,
  }) {
    return FloorMaterial(
      name: name ?? this.name,
      type: type ?? this.type,
      primaryColor: primaryColor ?? this.primaryColor,
      secondaryColor: secondaryColor ?? this.secondaryColor,
      price: price ?? this.price,
    );
  }
}

class PredefinedMaterials {
  static final FloorMaterial defaultMaterial = FloorMaterial(
    name: 'default',
    type: FloorMaterialType.tiles,
    primaryColor: const Color(0xFFC0C0C0),
    secondaryColor: const Color(0xFFD0D0D0),
    price: 2.0,
  );

  static final List<FloorMaterial> all = [
    defaultMaterial,
    FloorMaterial(
      name: 'Light Wood',
      type: FloorMaterialType.wood,
      primaryColor: const Color(0xFFDEB887),
      secondaryColor: const Color(0xFFD2B48C),
      price: 5.0,
    ),
    FloorMaterial(
      name: 'Dark Wood',
      type: FloorMaterialType.wood,
      primaryColor: const Color(0xFF8B4513),
      secondaryColor: const Color(0xFFA0522D),
      price: 6.0,
    ),
    FloorMaterial(
      name: 'Gray Carpet',
      type: FloorMaterialType.carpet,
      primaryColor: const Color(0xFF808080),
      secondaryColor: const Color(0xFF888888),
      price: 3.5,
    ),
    FloorMaterial(
      name: 'Blue Tiles',
      type: FloorMaterialType.tiles,
      primaryColor: const Color(0xFF4682B4),
      secondaryColor: const Color(0xFF5F9EA0),
      price: 4.5,
    ),
    FloorMaterial(
      name: 'Terracotta Tiles',
      type: FloorMaterialType.tiles,
      primaryColor: const Color(0xFFE2725B),
      secondaryColor: const Color(0xFFCD5C5C),
      price: 5.5,
    ),
  ];

  static FloorMaterial getMaterialByName(String name) {
    return all.firstWhere(
      (m) => m.name == name,
      orElse: () => defaultMaterial,
    );
  }
}

