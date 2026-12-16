/// Client-side display flow for seller order progression.
///
/// The database RPC remains the authority and independently validates every
/// transition. This helper only determines which next action the UI may show.
class SellerOrderWorkflow {
  SellerOrderWorkflow._();

  static String? nextStatus(String current) => switch (current) {
        'placed' => 'accepted',
        'accepted' => 'preparing',
        'preparing' => 'ready',
        _ => null,
      };
}
