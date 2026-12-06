import '../core/api_client.dart';
import '../models/product.dart';

/// Barkod ile ürün verisini backend üzerinden getiren repository.
class ProductRepository {
  const ProductRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<Product> fetchByBarcode(String barcode) async {
    final cleaned = barcode.replaceAll(RegExp(r'[\s\-]'), '');
    final json = await _apiClient.getJson('/v1/products/$cleaned');
    return Product.fromJson(json);
  }
}
