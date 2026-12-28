import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

import 'settings_service.dart';

/// 広告完全削除(買い切り)の課金アイテムID。
/// Google Play Console でアプリ内アイテムとしてこの ID を登録すること。
const String kRemoveAdsProductId = 'remove_ads_lifetime';

/// 「広告完全削除」の買い切り課金を扱うサービス。
///
/// バナー広告のみで運用し、価値を感じたユーザーが買い切りで広告を消せる
/// フリーミアムモデルを想定している。
class PurchaseService {
  PurchaseService({SettingsService? settingsService})
    : _settingsService = settingsService ?? SettingsService();

  final SettingsService _settingsService;
  // 使うときまで取得しない(生成時に取得すると、課金を使わない画面の
  // テストでも Play 課金への接続が始まってしまう)。
  late final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  final _adsRemovedController = StreamController<bool>.broadcast();
  Stream<bool> get adsRemovedStream => _adsRemovedController.stream;

  ProductDetails? _removeAdsProduct;
  ProductDetails? get removeAdsProduct => _removeAdsProduct;

  Future<void> initialize() async {
    // Play Billing が使えない端末(Playサービス非搭載など)でもアプリ本体の
    // 起動を妨げないよう、課金関連の失敗はすべてここで吸収する。
    try {
      final available = await _iap.isAvailable();
      if (!available) return;

      _subscription = _iap.purchaseStream.listen(
        _handlePurchaseUpdates,
        onError: (Object _) {},
      );

      final response = await _iap.queryProductDetails({kRemoveAdsProductId});
      for (final product in response.productDetails) {
        if (product.id == kRemoveAdsProductId) {
          _removeAdsProduct = product;
        }
      }
    } catch (_) {
      // 課金機能なしで続行
    }
  }

  Future<void> buyRemoveAds() => _buy(_removeAdsProduct);

  Future<void> _buy(ProductDetails? product) async {
    if (product == null) return;
    final purchaseParam = PurchaseParam(productDetails: product);
    try {
      await _iap.buyNonConsumable(purchaseParam: purchaseParam);
    } catch (_) {
      // ストアに接続できない等。購入は成立していないので何もしない
      // (成立した場合は purchaseStream 経由で反映される)。
    }
  }

  Future<void> restorePurchases() async {
    try {
      await _iap.restorePurchases();
    } catch (_) {
      // ストアに接続できない等。復元できる購入が無いのと同じ扱いにする。
    }
  }

  Future<void> _handlePurchaseUpdates(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      final unlocked =
          purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored;

      if (unlocked && purchase.productID == kRemoveAdsProductId) {
        await _settingsService.setAdsRemoved(true);
        _adsRemovedController.add(true);
      }

      if (purchase.pendingCompletePurchase) {
        await _iap.completePurchase(purchase);
      }
    }
  }

  void dispose() {
    _subscription?.cancel();
    _adsRemovedController.close();
  }
}
