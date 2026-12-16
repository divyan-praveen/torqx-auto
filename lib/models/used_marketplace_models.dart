bool _parseBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    return s == 'true' || s == '1';
  }
  return false;
}

int _parseInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

List<String> _parseStringList(dynamic v) {
  if (v is List) {
    return v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }
  return const [];
}

class DealerProfile {
  final int id;
  final int ownerUserId;
  final String dealershipName;
  final String? gstin;
  final bool isGstVerified;
  final String? gstLegalName;
  final String? gstRegisteredAddress;
  final String? logoUrl;
  final bool isVerified;
  final bool isActive;

  const DealerProfile({
    required this.id,
    required this.ownerUserId,
    required this.dealershipName,
    this.gstin,
    this.isGstVerified = false,
    this.gstLegalName,
    this.gstRegisteredAddress,
    this.logoUrl,
    this.isVerified = false,
    this.isActive = true,
  });

  factory DealerProfile.fromJson(Map<String, dynamic> json) {
    return DealerProfile(
      id: _parseInt(json['id']),
      ownerUserId: _parseInt(json['owner_user_id']),
      dealershipName: (json['dealership_name'] ?? '').toString(),
      gstin: json['gstin']?.toString(),
      isGstVerified: _parseBool(json['is_gst_verified']),
      gstLegalName: json['gst_legal_name']?.toString(),
      gstRegisteredAddress: json['gst_registered_address']?.toString(),
      logoUrl: json['logo_url']?.toString(),
      isVerified: _parseBool(json['is_verified']),
      isActive: json['is_active'] == null ? true : _parseBool(json['is_active']),
    );
  }
}

class DealerBranch {
  final int id;
  final int dealerId;
  final String branchName;
  final String? pincode;
  final String city;
  final String? state;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;
  final String? branchPhone;
  final bool showBranchPhone;
  final int? managerUserId;
  final String? managerName;
  final String? managerPhone;
  final String? managerEmail;
  final String? dealershipName;
  final bool isActive;

  const DealerBranch({
    required this.id,
    required this.dealerId,
    required this.branchName,
    this.pincode,
    required this.city,
    this.state,
    this.address,
    this.latitude,
    this.longitude,
    this.distanceKm,
    this.branchPhone,
    this.showBranchPhone = true,
    this.managerUserId,
    this.managerName,
    this.managerPhone,
    this.managerEmail,
    this.dealershipName,
    this.isActive = true,
  });

  factory DealerBranch.fromJson(Map<String, dynamic> json) {
    return DealerBranch(
      id: _parseInt(json['id']),
      dealerId: _parseInt(json['dealer_id']),
      branchName: (json['branch_name'] ?? '').toString(),
      pincode: json['pincode']?.toString(),
      city: (json['city'] ?? '').toString(),
      state: json['state']?.toString(),
      address: json['address']?.toString(),
      latitude: json['latitude'] != null ? double.tryParse('${json['latitude']}') : null,
      longitude: json['longitude'] != null ? double.tryParse('${json['longitude']}') : null,
      branchPhone: json['branch_phone']?.toString(),
      showBranchPhone: json['show_branch_phone'] == null ? true : _parseBool(json['show_branch_phone']),
      managerUserId: json['manager_user_id'] != null ? _parseInt(json['manager_user_id']) : null,
      managerName: json['manager_name']?.toString(),
      managerPhone: json['manager_phone']?.toString(),
      managerEmail: json['manager_email']?.toString(),
      dealershipName: json['dealership_name']?.toString(),
      isActive: json['is_active'] == null ? true : _parseBool(json['is_active']),
    );
  }
}

class UsedVehicleListing {
  final int id;
  final int sellerUserId;
  final String? sellerName;
  final String? sellerAvatarUrl;
  final String sellerType; // 'individual' | 'dealer'
  final int? dealerId;
  final int? branchId;
  final String? dealershipName;
  final String? dealerLogoUrl;
  final bool dealerIsVerified;
  final bool dealerIsGstVerified;
  final String? branchName;
  final String? branchCity;
  final String? branchAddress;
  final String? branchPhone;
  final bool showBranchPhone;
  final double? branchLatitude;
  final double? branchLongitude;
  final String vehicleCategory; // 'car' | 'bike'
  final int? catalogModelId;
  final String brand;
  final String modelName;
  final String? variantName;
  final int mfgYear;
  final String fuelType;
  final String transmission;
  final int kmDriven;
  final int ownerNumber;
  final String? color;
  final int askingPrice;
  final String? maskedPlate;
  final String? registrationNumber;
  final String? registrationRto;
  final bool isPlateVerified;
  final bool isAdminVerified;
  final bool canRenew;
  final String city;
  final String? locality;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;
  final String? description;
  final List<String> features;
  final List<String> photoUrls;
  final String? contactPhone;
  final bool showPhoneToLoggedIn;
  final String status;
  final int renewalCount;
  final int? daysRemaining;
  final String? expiresAt;
  final String? createdAt;

  const UsedVehicleListing({
    required this.id,
    required this.sellerUserId,
    this.sellerName,
    this.sellerAvatarUrl,
    required this.sellerType,
    this.dealerId,
    this.branchId,
    this.dealershipName,
    this.dealerLogoUrl,
    this.dealerIsVerified = false,
    this.dealerIsGstVerified = false,
    this.branchName,
    this.branchCity,
    this.branchAddress,
    this.branchPhone,
    this.showBranchPhone = true,
    this.branchLatitude,
    this.branchLongitude,
    required this.vehicleCategory,
    this.catalogModelId,
    required this.brand,
    required this.modelName,
    this.variantName,
    required this.mfgYear,
    required this.fuelType,
    required this.transmission,
    required this.kmDriven,
    required this.ownerNumber,
    this.color,
    required this.askingPrice,
    this.maskedPlate,
    this.registrationNumber,
    this.registrationRto,
    this.isPlateVerified = false,
    this.isAdminVerified = false,
    this.canRenew = false,
    required this.city,
    this.locality,
    this.latitude,
    this.longitude,
    this.distanceKm,
    this.description,
    this.features = const [],
    required this.photoUrls,
    this.contactPhone,
    this.showPhoneToLoggedIn = false,
    this.status = 'active',
    this.renewalCount = 0,
    this.daysRemaining,
    this.expiresAt,
    this.createdAt,
  });

  bool get isDealer => sellerType == 'dealer';

  String? get formattedDistance {
    if (distanceKm == null) return null;
    if (distanceKm! < 5.0) return 'Nearby';
    return '${distanceKm! >= 10 ? distanceKm!.round() : distanceKm!.toStringAsFixed(1)} km';
  }

  String get dialableBranchPhone {
    final raw = (branchPhone != null && branchPhone!.trim().isNotEmpty)
        ? branchPhone!
        : (contactPhone ?? '');
    return raw.replaceAll(RegExp(r'[^0-9+]'), '');
  }

  String get displayTitle {
    final parts = [brand, modelName, if (variantName != null && variantName!.isNotEmpty) variantName!];
    return parts.join(' ');
  }

  factory UsedVehicleListing.fromJson(Map<String, dynamic> json) {
    final parsedDaysRemaining =
        json['days_remaining'] != null ? _parseInt(json['days_remaining']) : null;
    final parsedCanRenew = json['can_renew'] != null
        ? _parseBool(json['can_renew'])
        : (parsedDaysRemaining != null && parsedDaysRemaining <= 2);

    final parsedLat =
        json['latitude'] != null ? double.tryParse('${json['latitude']}') : null;
    final parsedLng =
        json['longitude'] != null ? double.tryParse('${json['longitude']}') : null;
    final parsedBranchLat = json['branch_latitude'] != null
        ? double.tryParse('${json['branch_latitude']}')
        : parsedLat;
    final parsedBranchLng = json['branch_longitude'] != null
        ? double.tryParse('${json['branch_longitude']}')
        : parsedLng;

    return UsedVehicleListing(
      id: _parseInt(json['id']),
      sellerUserId: _parseInt(json['seller_user_id']),
      sellerName: json['seller_name']?.toString(),
      sellerAvatarUrl: json['seller_avatar_url']?.toString(),
      sellerType: (json['seller_type'] ?? 'individual').toString(),
      dealerId: json['dealer_id'] != null ? _parseInt(json['dealer_id']) : null,
      branchId: json['branch_id'] != null ? _parseInt(json['branch_id']) : null,
      dealershipName: json['dealership_name']?.toString(),
      dealerLogoUrl: json['dealer_logo_url']?.toString(),
      dealerIsVerified: _parseBool(json['dealer_is_verified']),
      dealerIsGstVerified: _parseBool(json['dealer_is_gst_verified']),
      branchName: json['branch_name']?.toString(),
      branchCity: json['branch_city']?.toString(),
      branchAddress: json['branch_address']?.toString(),
      branchPhone: (json['branch_phone'] ?? json['branchPhone'])?.toString(),
      showBranchPhone: json['show_branch_phone'] == null
          ? true
          : (json['show_branch_phone'] == true || json['show_branch_phone'] == 1),
      branchLatitude: parsedBranchLat,
      branchLongitude: parsedBranchLng,
      vehicleCategory: (json['vehicle_category'] ?? 'car').toString(),
      catalogModelId: json['catalog_model_id'] != null ? _parseInt(json['catalog_model_id']) : null,
      brand: (json['brand'] ?? '').toString(),
      modelName: (json['model_name'] ?? '').toString(),
      variantName: json['variant_name']?.toString(),
      mfgYear: _parseInt(json['mfg_year']),
      fuelType: (json['fuel_type'] ?? '').toString(),
      transmission: (json['transmission'] ?? '').toString(),
      kmDriven: _parseInt(json['km_driven']),
      ownerNumber: _parseInt(json['owner_number'], 1),
      color: json['color']?.toString(),
      askingPrice: _parseInt(json['asking_price']),
      maskedPlate: json['masked_plate']?.toString(),
      registrationNumber: json['registration_number']?.toString(),
      registrationRto: json['registration_rto']?.toString(),
      isPlateVerified: _parseBool(json['is_plate_verified']),
      isAdminVerified: _parseBool(json['is_admin_verified']),
      canRenew: parsedCanRenew,
      city: (json['city'] ?? '').toString(),
      locality: json['locality']?.toString(),
      latitude: parsedLat,
      longitude: parsedLng,
      distanceKm: json['distance_km'] != null
          ? double.tryParse('${json['distance_km']}')
          : null,
      description: json['description']?.toString(),
      features: _parseStringList(json['features']),
      photoUrls: _parseStringList(json['photo_urls']),
      contactPhone: json['contact_phone']?.toString(),
      showPhoneToLoggedIn: _parseBool(json['show_phone_to_logged_in']),
      status: (json['status'] ?? 'active').toString(),
      renewalCount: _parseInt(json['renewal_count']),
      daysRemaining: parsedDaysRemaining,
      expiresAt: json['expires_at']?.toString(),
      createdAt: json['created_at']?.toString(),
    );
  }
}

class UsedChatThread {
  final int id;
  final int listingId;
  final int buyerUserId;
  final int sellerUserId;
  final int? branchId;
  final bool phoneShared;
  final String? lastMessageText;
  final String? lastMessageAt;
  final int buyerUnreadCount;
  final int sellerUnreadCount;
  final String brand;
  final String modelName;
  final int mfgYear;
  final int askingPrice;
  final List<String> photoUrls;
  final String listingStatus;
  final String? sellerName;
  final String? buyerName;
  final String? dealershipName;
  final String? branchName;

  const UsedChatThread({
    required this.id,
    required this.listingId,
    required this.buyerUserId,
    required this.sellerUserId,
    this.branchId,
    this.phoneShared = false,
    this.lastMessageText,
    this.lastMessageAt,
    this.buyerUnreadCount = 0,
    this.sellerUnreadCount = 0,
    required this.brand,
    required this.modelName,
    required this.mfgYear,
    required this.askingPrice,
    required this.photoUrls,
    this.listingStatus = 'active',
    this.sellerName,
    this.buyerName,
    this.dealershipName,
    this.branchName,
  });

  factory UsedChatThread.fromJson(Map<String, dynamic> json) {
    return UsedChatThread(
      id: _parseInt(json['id']),
      listingId: _parseInt(json['listing_id']),
      buyerUserId: _parseInt(json['buyer_user_id']),
      sellerUserId: _parseInt(json['seller_user_id']),
      branchId: json['branch_id'] != null ? _parseInt(json['branch_id']) : null,
      phoneShared: _parseBool(json['phone_shared']),
      lastMessageText: json['last_message_text']?.toString(),
      lastMessageAt: json['last_message_at']?.toString(),
      buyerUnreadCount: _parseInt(json['buyer_unread_count']),
      sellerUnreadCount: _parseInt(json['seller_unread_count']),
      brand: (json['brand'] ?? '').toString(),
      modelName: (json['model_name'] ?? '').toString(),
      mfgYear: _parseInt(json['mfg_year']),
      askingPrice: _parseInt(json['asking_price']),
      photoUrls: _parseStringList(json['photo_urls']),
      listingStatus: (json['listing_status'] ?? 'active').toString(),
      sellerName: json['seller_name']?.toString(),
      buyerName: json['buyer_name']?.toString(),
      dealershipName: json['dealership_name']?.toString(),
      branchName: json['branch_name']?.toString(),
    );
  }
}

class UsedChatMessage {
  final int id;
  final int chatId;
  final int senderUserId;
  final String messageType; // 'text' | 'offer' | 'phone_card' | 'system'
  final String content;
  final String createdAt;
  final String status; // 'sent' | 'delivered' | 'read'

  const UsedChatMessage({
    required this.id,
    required this.chatId,
    required this.senderUserId,
    required this.messageType,
    required this.content,
    required this.createdAt,
    this.status = 'sent',
  });

  factory UsedChatMessage.fromJson(Map<String, dynamic> json) {
    return UsedChatMessage(
      id: _parseInt(json['id']),
      chatId: _parseInt(json['chat_id']),
      senderUserId: _parseInt(json['sender_user_id']),
      messageType: (json['message_type'] ?? 'text').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      status: (json['status'] ?? 'sent').toString(),
    );
  }
}

String formatUsedRupees(int rupees) {
  if (rupees >= 100000) {
    final lakh = rupees / 100000.0;
    return '₹${lakh.toStringAsFixed(2)} Lakh';
  }
  if (rupees >= 1000) {
    final s = rupees.toString();
    final last3 = s.substring(s.length - 3);
    final rest = s.substring(0, s.length - 3);
    return '₹$rest,$last3';
  }
  return '₹$rupees';
}

String formatKmDriven(int km) {
  final s = km.toString();
  if (s.length <= 3) return '$s km';
  final last3 = s.substring(s.length - 3);
  final rest = s.substring(0, s.length - 3);
  return '$rest,$last3 km';
}
