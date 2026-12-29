/// Subscription management links and labels.
///
/// The web/PWA build has no checkout and no iOS app: any active subscription
/// was bought in the Android app and is managed on Google Play. A browser on
/// macOS/iOS must not be sent to the App Store.
const googlePlaySubscriptionsUrl =
    'https://play.google.com/store/account/subscriptions';
const appStoreSubscriptionsUrl = 'https://apps.apple.com/account/subscriptions';

bool usesAppStoreSubscriptions({required bool isWeb, required bool isIOS}) =>
    !isWeb && isIOS;

Uri storeSubscriptionsUri({required bool isWeb, required bool isIOS}) =>
    Uri.parse(
      usesAppStoreSubscriptions(isWeb: isWeb, isIOS: isIOS)
          ? appStoreSubscriptionsUrl
          : googlePlaySubscriptionsUrl,
    );

String storeSubscriptionsLabel({required bool isWeb, required bool isIOS}) {
  if (usesAppStoreSubscriptions(isWeb: isWeb, isIOS: isIOS)) {
    return 'Gerenciar assinaturas na App Store';
  }
  return isWeb
      ? 'Abrir assinaturas na Google Play'
      : 'Gerenciar assinaturas na Google Play';
}
