/// 這個 build 的環境標記(`beta`／`production`)。
///
/// 建置時以 `--dart-define=TRIPLINE_ENVIRONMENT=beta` 帶入(`tool/app_environment.sh beta-defines`);
/// 沒帶一律是 production。**全 lib 只在這裡讀 `TRIPLINE_ENVIRONMENT`**(有測試守門),
/// 其他地方只問 [AppEnvironment.current],不自己讀 define。
/// stage 網址與 UAT OAuth client 不在這裡:它們由 `beta-defines` 在建置時覆寫,不進預設值。
enum AppEnvironment {
  production,
  beta;

  static const AppEnvironment current = _fromDefine;

  static const AppEnvironment _fromDefine =
      String.fromEnvironment('TRIPLINE_ENVIRONMENT') == 'beta'
      ? AppEnvironment.beta
      : AppEnvironment.production;

  /// 認不得的值一律退回 production(寧可當正式,不要把未知環境當 beta)。
  static AppEnvironment parse(String value) =>
      value == 'beta' ? AppEnvironment.beta : AppEnvironment.production;

  bool get isBeta => this == AppEnvironment.beta;
}
