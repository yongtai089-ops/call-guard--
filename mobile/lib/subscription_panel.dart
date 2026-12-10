import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const callGuardMonthlyProductId = 'call_guard_premium_monthly';

String obfuscatedAccountIdForUser(String userId) =>
    sha256.convert(utf8.encode(userId)).toString();

bool isSupportedThirtyDayTrialPricing({
  required int phaseCount,
  required int firstPriceAmountMicros,
  required String firstBillingPeriod,
  required int recurringPriceAmountMicros,
  required String recurringBillingPeriod,
}) =>
    phaseCount == 2 &&
    firstPriceAmountMicros == 0 &&
    firstBillingPeriod == 'P30D' &&
    recurringPriceAmountMicros > 0 &&
    recurringBillingPeriod == 'P1M';

bool isSupportedRegularMonthlyPricing({
  required int phaseCount,
  required int priceAmountMicros,
  required String billingPeriod,
}) =>
    phaseCount == 1 && priceAmountMicros > 0 && billingPeriod == 'P1M';

class _SubscriptionOffer {
  const _SubscriptionOffer({
    required this.product,
    required this.offerToken,
    required this.hasThirtyDayTrial,
    required this.recurringPrice,
  });
  final GooglePlayProductDetails product;
  final String offerToken;
  final bool hasThirtyDayTrial;
  final String recurringPrice;
}

class SubscriptionPanel extends StatefulWidget {
  const SubscriptionPanel({super.key, required this.userId});
  final String userId;
  @override
  State<SubscriptionPanel> createState() => _SubscriptionPanelState();
}

class _SubscriptionPanelState extends State<SubscriptionPanel> {
  final InAppPurchase _store = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;
  final Set<String> _inFlightTokens = <String>{};
  _SubscriptionOffer? _offer;
  bool _storeAvailable = false;
  bool _busy = false;
  bool _active = false;
  bool _billingReady = false;
  bool? _autoRenewEnabled;
  String? _expiryTime;
  String? _message;

  @override
  void initState() {
    super.initState();
    _purchaseSubscription = _store.purchaseStream.listen(
      _onPurchaseUpdates,
      onError: (_) {
        if (mounted) setState(() => _message = '購入状態を取得できません。時間をおいて再度お試しください。');
      },
    );
    _refresh();
  }

  @override
  void dispose() {
    _purchaseSubscription?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([_loadSubscriptionStatus(), _loadStoreProduct()]);
  }

  Future<void> _loadSubscriptionStatus() async {
    try {
      final response = await Supabase.instance.client.functions.invoke('get-subscription-status');
      if (response.status != 200 || response.data is! Map) {
        throw Exception('subscription_status_unavailable');
      }
      final data = response.data as Map;
      if (!mounted) return;
      setState(() {
        _active = data['active'] == true;
        _billingReady = data['billingReady'] == true;
        if (!_billingReady && !_active) {
          _message = '課金設定は準備中です。現在は定期購入を開始できません。';
        }
        _expiryTime = data['expiryTime']?.toString();
        _autoRenewEnabled = data['autoRenewEnabled'] is bool ? data['autoRenewEnabled'] as bool : null;
      });
    } catch (_) {
      if (mounted) setState(() => _message = '契約状態を確認できません。通信状況を確認してください。');
    }
  }

  Future<void> _loadStoreProduct() async {
    try {
      final available = await _store.isAvailable();
      if (!available) {
        if (mounted) setState(() => _storeAvailable = false);
        return;
      }
      final response = await _store.queryProductDetails({callGuardMonthlyProductId});
      if (response.error != null || response.notFoundIDs.contains(callGuardMonthlyProductId)) {
        if (mounted) {
          setState(() {
            _storeAvailable = true;
            _offer = null;
            _message = '定期購入商品が見つかりません。Play Consoleの商品設定とテスター配信設定を確認してください。';
          });
        }
        return;
      }

      _SubscriptionOffer? trialOffer;
      _SubscriptionOffer? regularOffer;
      for (final detail in response.productDetails.whereType<GooglePlayProductDetails>()) {
        final index = detail.subscriptionIndex;
        final offers = detail.productDetails.subscriptionOfferDetails;
        if (index == null || offers == null || index < 0 || index >= offers.length) continue;
        final offer = offers[index];
        final token = detail.offerToken;
        final phases = offer.pricingPhases;
        if (token == null || token.isEmpty || phases.isEmpty) continue;
        final first = phases.first;
        final recurring = phases.last;
        if (isSupportedThirtyDayTrialPricing(
          phaseCount: phases.length,
          firstPriceAmountMicros: first.priceAmountMicros,
          firstBillingPeriod: first.billingPeriod,
          recurringPriceAmountMicros: recurring.priceAmountMicros,
          recurringBillingPeriod: recurring.billingPeriod,
        )) {
          trialOffer ??= _SubscriptionOffer(
            product: detail,
            offerToken: token,
            hasThirtyDayTrial: true,
            recurringPrice: recurring.formattedPrice,
          );
        } else if (offer.offerId == null &&
            isSupportedRegularMonthlyPricing(
              phaseCount: phases.length,
              priceAmountMicros: first.priceAmountMicros,
              billingPeriod: first.billingPeriod,
            )) {
          regularOffer ??= _SubscriptionOffer(
            product: detail,
            offerToken: token,
            hasThirtyDayTrial: false,
            recurringPrice: first.formattedPrice,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _storeAvailable = true;
        _offer = trialOffer ?? regularOffer;
        if (_offer == null) {
          _message = '利用可能な月額プランを取得できません。Play Consoleの基本プランとオファー設定を確認してください。';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _storeAvailable = false;
          _message = 'Google Playに接続できません。時間をおいて再度お試しください。';
        });
      }
    }
  }

  void _onPurchaseUpdates(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      _handlePurchase(purchase);
    }
  }

  Future<void> _handlePurchase(PurchaseDetails purchase) async {
    if (purchase.productID != callGuardMonthlyProductId) return;
    if (purchase.status == PurchaseStatus.pending) {
      if (mounted) setState(() => _message = 'Google Playで購入処理中です。完了するまでお待ちください。');
      return;
    }
    if (purchase.status == PurchaseStatus.error) {
      if (mounted) setState(() => _message = '購入できませんでした。Google Playのお支払い状況をご確認ください。');
      return;
    }
    if (purchase.status == PurchaseStatus.canceled) {
      if (mounted) setState(() => _message = '購入をキャンセルしました。');
      return;
    }
    if (purchase.status != PurchaseStatus.purchased && purchase.status != PurchaseStatus.restored) return;

    final token = purchase.verificationData.serverVerificationData;
    if (token.isEmpty || !_inFlightTokens.add(token)) return;
    if (mounted) setState(() { _busy = true; _message = '購入内容をサーバーで確認しています…'; });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'verify-play-purchase',
        body: {'productId': purchase.productID, 'purchaseToken': token},
      );
      final data = response.data;
      if (response.status != 200 || data is! Map || data['verified'] != true) {
        throw Exception('purchase_verification_failed');
      }
      if (purchase.pendingCompletePurchase) await _store.completePurchase(purchase);
      await _loadSubscriptionStatus();
      if (mounted) {
        setState(() => _message = data['active'] == true
            ? '定期購入を確認しました。契約状態を同期しました。'
            : '購入情報は確認できましたが、現在有効な契約はありません。');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = '購入は受け付けられましたが、サーバー確認が完了していません。通信状況を確認して再度お試しください。');
      }
    } finally {
      _inFlightTokens.remove(token);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startPurchase() async {
    final offer = _offer;
    if (offer == null || _busy || _active) return;
    setState(() { _busy = true; _message = null; });
    try {
      final param = GooglePlayPurchaseParam(
        productDetails: offer.product,
        offerToken: offer.offerToken,
        applicationUserName: obfuscatedAccountIdForUser(widget.userId),
      );
      final started = await _store.buyNonConsumable(purchaseParam: param);
      if (!started && mounted) setState(() => _message = '購入画面を開始できませんでした。Google Playの状態をご確認ください。');
    } catch (_) {
      if (mounted) setState(() => _message = '購入を開始できませんでした。時間をおいて再度お試しください。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restorePurchases() async {
    if (_busy) return;
    setState(() { _busy = true; _message = '過去の購入を確認しています…'; });
    try {
      await _store.restorePurchases();
      if (mounted) setState(() => _message = '購入情報の確認を開始しました。完了までお待ちください。');
    } catch (_) {
      if (mounted) setState(() => _message = '購入を復元できませんでした。Google Playアカウントをご確認ください。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiry = DateTime.tryParse(_expiryTime ?? '');
    final offer = _offer;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Call Guard 定期購入', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)), 
          const SizedBox(height: 8),
          if (_active) ...[
            const Row(children: [
              Icon(Icons.verified, color: Color(0xFF67D5FF)),
              SizedBox(width: 8),
              Text('定期購入は有効です', style: TextStyle(fontWeight: FontWeight.bold)), 
            ]),
            if (expiry != null) Text('有効期限：${expiry.toLocal().toString().substring(0, 16)}'),
            if (_autoRenewEnabled == false) const Text('自動更新は停止されています。有効期限までは利用できます。'),
          ] else ...[
            const Text('無料体験の対象者は30日間無料、その後はGoogle Playに表示される月額料金で自動更新されます。'),
            if (offer != null)
              Text(
                offer.hasThirtyDayTrial
                    ? '30日間無料、その後 ${offer.recurringPrice}/月で自動更新されます。'
                    : '無料体験は適用されません。${offer.recurringPrice}/月で自動更新されます。',
                style: const TextStyle(color: Color(0xFF67D5FF)),
              )
            else if (!_storeAvailable)
              const Text('Google Playの商品情報を確認できません。'),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: offer == null || _busy || !_billingReady ? null : _startPurchase,
              child: Text(offer?.hasThirtyDayTrial == true ? '30日間無料で試す' : '月額プランを申し込む'),
            ),
          ],
          TextButton(
            onPressed: _busy || !_billingReady ? null : _restorePurchases,
            child: const Text('購入を復元'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_message!, style: const TextStyle(color: Color(0xFF67D5FF))),
            ),
          const SizedBox(height: 4),
          const Text(
            '契約状態はサーバーで検証します。解約・お支払い方法の変更はGoogle Playの「お支払いと定期購入」から行えます。',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ]),
      ),
    );
  }
}
