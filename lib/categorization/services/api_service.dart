/// API service for package categories from SmartPub Worker
library;

import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/package_category.dart';

/// Service for fetching package data from SmartPub Worker API
class ApiService {
  /// Creates an API service
  const ApiService({
    this.baseUrl = 'https://smartpub-worker.smartpub.workers.dev',
  });

  /// Base URL for the API
  final String baseUrl;

  /// Fetch categories for multiple packages
  Future<List<PackageCategory>> fetchPackages(
    List<String> packageNames,
  ) async {
    if (packageNames.isEmpty) return <PackageCategory>[];

    try {
      final String packagesParam = packageNames.join(',');
      final String url = '$baseUrl/category?packages=$packagesParam';

      final http.Response response = await http.get(Uri.parse(url));

      if (response.statusCode != 200) return <PackageCategory>[];

      final dynamic decoded = jsonDecode(response.body);
      if (decoded is! Map) return <PackageCategory>[];
      final dynamic packagesData = decoded['packages'];
      if (packagesData is! List) return <PackageCategory>[];

      return packagesData
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> p) =>
              PackageCategory.fromJson(Map<String, dynamic>.from(p)))
          .toList();
    } catch (e) {
      return <PackageCategory>[];
    }
  }

  /// Fetch category for a single package
  Future<PackageCategory?> fetchPackage(String packageName) async {
    final List<PackageCategory> results =
        await fetchPackages(<String>[packageName]);
    return results.isEmpty ? null : results.first;
  }
}
