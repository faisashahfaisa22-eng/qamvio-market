import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/widgets/image_search.dart';

void main() {
  test('offer local and original labels once in relevance order', () {
    expect(searchTerms([' Apple ', 'apple', '', 'Watch', 'Laptop']),
      ['مڼه', 'سیب', 'apple', 'ساعت', 'watch', 'laptop']);
    expect(searchTerms([]), isEmpty);
  });
}
