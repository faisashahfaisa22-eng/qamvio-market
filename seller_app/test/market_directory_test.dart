import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/features/market_directory.dart';

void main() {
  test('shop search matches shop name, district, and description', () {
    final shops = [
      {
        'id': '1',
        'name': 'Kabul Electronics',
        'district': 'Kabul',
        'description': 'Phones and accessories',
      },
      {
        'id': '2',
        'name': 'Jalalabad Fashion',
        'district': 'Jalalabad',
        'description': 'Clothing store',
      },
    ];

    expect(
      filterDirectoryShops(shops, 'Jalalabad').map((shop) => shop['id']),
      ['2'],
    );
    expect(
      filterDirectoryShops(shops, 'accessories').map((shop) => shop['id']),
      ['1'],
    );
  });

  test('product search respects selected shop and category', () {
    final shops = [
      {'id': 'shop-1', 'name': 'Kabul Electronics'},
      {'id': 'shop-2', 'name': 'Jalalabad Fashion'},
    ];
    final products = [
      {
        'id': 'p-1',
        'shop_id': 'shop-1',
        'category_id': 'electronics',
        'name': 'Mobile Phone',
        'description': 'Android smartphone',
      },
      {
        'id': 'p-2',
        'shop_id': 'shop-2',
        'category_id': 'clothing',
        'name': 'Jacket',
        'description': 'Winter wear',
      },
    ];

    final result = filterDirectoryProducts(
      products: products,
      shops: shops,
      query: 'Kabul',
      shopId: 'shop-1',
      categoryId: 'electronics',
    );

    expect(result.map((product) => product['id']), ['p-1']);
    expect(
      filterDirectoryProducts(
        products: products,
        shops: shops,
        query: '',
        shopId: 'shop-1',
      ).map((product) => product['id']),
      ['p-1'],
    );
  });
}
