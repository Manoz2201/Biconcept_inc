enum RealtyProjectType {
  residential,
  commercial,
  plotted,
  mixedUse,
  industrial;

  String get label => switch (this) {
        residential => 'Residential',
        commercial => 'Commercial',
        plotted => 'Plotted',
        mixedUse => 'Mixed use',
        industrial => 'Industrial',
      };

  static RealtyProjectType fromName(String? value) {
    for (final item in values) {
      if (item.name == value) return item;
    }
    return residential;
  }
}

enum RealtyUnitType {
  apartment,
  villa,
  plot,
  office,
  shop,
  penthouse,
  studio,
  warehouse,
  floor;

  String get label => switch (this) {
        apartment => 'Apartment',
        villa => 'Villa',
        plot => 'Plot',
        office => 'Office',
        shop => 'Shop',
        penthouse => 'Penthouse',
        studio => 'Studio',
        warehouse => 'Warehouse',
        floor => 'Floor',
      };

  static RealtyUnitType fromName(String? value) {
    for (final item in values) {
      if (item.name == value) return item;
    }
    return apartment;
  }
}

enum RealtyUnitStatus {
  available,
  reserved,
  sold,
  blocked;

  String get label => switch (this) {
        available => 'Available',
        reserved => 'Reserved',
        sold => 'Sold',
        blocked => 'Blocked',
      };

  static RealtyUnitStatus fromName(String? value) {
    for (final item in values) {
      if (item.name == value) return item;
    }
    return available;
  }
}

class RealtyInventoryUnit {
  RealtyInventoryUnit({
    required this.id,
    required this.projectId,
    required this.unitNumber,
    this.type = RealtyUnitType.apartment,
    this.status = RealtyUnitStatus.available,
    this.tower = '',
    this.floor = '',
    this.bedrooms,
    this.bathrooms,
    this.areaSqft,
    this.price,
    this.facing = '',
    this.details = '',
  });

  final String id;
  final String projectId;
  String unitNumber;
  RealtyUnitType type;
  RealtyUnitStatus status;
  String tower;
  String floor;
  double? bedrooms;
  double? bathrooms;
  double? areaSqft;
  double? price;
  String facing;
  String details;

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'unitNumber': unitNumber,
        'type': type.name,
        'status': status.name,
        'tower': tower,
        'floor': floor,
        'bedrooms': bedrooms,
        'bathrooms': bathrooms,
        'areaSqft': areaSqft,
        'price': price,
        'facing': facing,
        'details': details,
      };

  factory RealtyInventoryUnit.fromJson(Map<String, dynamic> json) {
    return RealtyInventoryUnit(
      id: json['id']?.toString() ?? '',
      projectId: json['projectId']?.toString() ?? '',
      unitNumber: json['unitNumber']?.toString() ?? '',
      type: RealtyUnitType.fromName(json['type']?.toString()),
      status: RealtyUnitStatus.fromName(json['status']?.toString()),
      tower: json['tower']?.toString() ?? '',
      floor: json['floor']?.toString() ?? '',
      bedrooms: (json['bedrooms'] as num?)?.toDouble(),
      bathrooms: (json['bathrooms'] as num?)?.toDouble(),
      areaSqft: (json['areaSqft'] as num?)?.toDouble(),
      price: (json['price'] as num?)?.toDouble(),
      facing: json['facing']?.toString() ?? '',
      details: json['details']?.toString() ?? '',
    );
  }
}

class RealtyProject {
  RealtyProject({
    required this.id,
    required this.name,
    this.type = RealtyProjectType.residential,
    this.city = '',
    this.location = '',
    this.address = '',
    this.developer = '',
    this.rera = '',
    this.description = '',
    this.amenities = '',
    List<RealtyInventoryUnit>? units,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : units = units ?? <RealtyInventoryUnit>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String name;
  RealtyProjectType type;
  String city;
  String location;
  String address;
  String developer;
  String rera;
  String description;
  String amenities;
  final List<RealtyInventoryUnit> units;
  final DateTime createdAt;
  DateTime updatedAt;

  int get availableCount => units.where((unit) => unit.status == RealtyUnitStatus.available).length;
  int get soldCount => units.where((unit) => unit.status == RealtyUnitStatus.sold).length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'city': city,
        'location': location,
        'address': address,
        'developer': developer,
        'rera': rera,
        'description': description,
        'amenities': amenities,
        'units': [for (final unit in units) unit.toJson()],
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory RealtyProject.fromJson(Map<String, dynamic> json) {
    final rawUnits = json['units'];
    return RealtyProject(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      type: RealtyProjectType.fromName(json['type']?.toString()),
      city: json['city']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      developer: json['developer']?.toString() ?? '',
      rera: json['rera']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      amenities: json['amenities']?.toString() ?? '',
      units: [
        if (rawUnits is List)
          for (final item in rawUnits)
            if (item is Map) RealtyInventoryUnit.fromJson(Map<String, dynamic>.from(item)),
      ],
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }

  RealtyInventoryUnit? unitById(String unitId) {
    for (final unit in units) {
      if (unit.id == unitId) return unit;
    }
    return null;
  }
}

enum RealtyInterestStage {
  interested,
  siteVisit,
  negotiation,
  booked,
  dropped;

  String get label => switch (this) {
        interested => 'Interested',
        siteVisit => 'Site visit',
        negotiation => 'Negotiation',
        booked => 'Booked',
        dropped => 'Dropped',
      };

  static RealtyInterestStage fromName(String? value) {
    for (final item in values) {
      if (item.name == value) return item;
    }
    return interested;
  }
}

class RealtyBuyerInterest {
  RealtyBuyerInterest({
    required this.id,
    required this.clientId,
    this.clientName = '',
    this.clientPhone = '',
    this.clientEmail = '',
    required this.projectId,
    List<String>? unitIds,
    this.stage = RealtyInterestStage.interested,
    this.note = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : unitIds = unitIds ?? <String>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String clientId;
  String clientName;
  String clientPhone;
  String clientEmail;
  String projectId;
  final List<String> unitIds;
  RealtyInterestStage stage;
  String note;
  final DateTime createdAt;
  DateTime updatedAt;

  bool get isProjectWide => unitIds.isEmpty;

  bool coversUnit(String unitId) => isProjectWide || unitIds.contains(unitId);

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientId': clientId,
        'clientName': clientName,
        'clientPhone': clientPhone,
        'clientEmail': clientEmail,
        'projectId': projectId,
        'unitIds': unitIds,
        'stage': stage.name,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory RealtyBuyerInterest.fromJson(Map<String, dynamic> json) {
    final rawUnits = json['unitIds'];
    return RealtyBuyerInterest(
      id: json['id']?.toString() ?? '',
      clientId: json['clientId']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? '',
      clientPhone: json['clientPhone']?.toString() ?? '',
      clientEmail: json['clientEmail']?.toString() ?? '',
      projectId: json['projectId']?.toString() ?? '',
      unitIds: [
        if (rawUnits is List)
          for (final item in rawUnits)
            if (item.toString().trim().isNotEmpty) item.toString(),
      ],
      stage: RealtyInterestStage.fromName(json['stage']?.toString()),
      note: json['note']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }
}

String realtyInterestUnitsLabel(RealtyProject? project, RealtyBuyerInterest interest) {
  if (interest.isProjectWide) return 'Whole project';
  if (project == null) {
    return interest.unitIds.length == 1 ? '1 unit' : '${interest.unitIds.length} units';
  }
  final labels = [
    for (final id in interest.unitIds) project.unitById(id)?.unitNumber ?? id,
  ];
  return labels.join(', ');
}
