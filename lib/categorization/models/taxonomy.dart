/// Canonical category taxonomy and macro-group hierarchy for SmartPub.
library;

/// Canonical category names, macro-group mappings, and priority ordering.
class CategoryTaxonomy {
  CategoryTaxonomy._();

  static const String sdk = 'SDK';
  static const String stateManagement = 'State Management';
  static const String networking = 'Networking';
  static const String database = 'Database';
  static const String storage = 'Storage';
  static const String uiComponents = 'UI Components';
  static const String navigation = 'Navigation';
  static const String authentication = 'Authentication';
  static const String firebase = 'Firebase';
  static const String animation = 'Animation';
  static const String charts = 'Charts';
  static const String forms = 'Forms';
  static const String maps = 'Maps';
  static const String mediaCamera = 'Media & Camera';
  static const String mlAi = 'ML & AI';
  static const String testing = 'Testing';
  static const String developmentTools = 'Development Tools';
  static const String utilities = 'Utilities';
  static const String miscellaneous = 'Miscellaneous';

  // Macro-groups used when project imported dependency count is small/sparse.
  static const String macroCoreState = 'Core & State';
  static const String macroNetworkingData = 'Networking & Data';
  static const String macroUiMedia = 'UI & Media';
  static const String macroTestingDevTools = 'Testing & Dev Tools';

  /// Fine-grained categories scored by the client-side ML classifier.
  static const List<String> fineCategories = <String>[
    stateManagement,
    networking,
    database,
    storage,
    uiComponents,
    navigation,
    authentication,
    firebase,
    animation,
    charts,
    forms,
    maps,
    mediaCamera,
    mlAi,
    testing,
    developmentTools,
    utilities,
  ];

  /// All user-facing categories available in interactive selection.
  static const List<String> interactiveCategories = <String>[
    ...fineCategories,
    miscellaneous,
  ];

  /// Mapping from fine-grained categories to coarser macro-groups.
  static const Map<String, String> macroGroupMap = <String, String>{
    sdk: sdk,
    stateManagement: macroCoreState,
    navigation: macroCoreState,
    networking: macroNetworkingData,
    'HTTP Clients': macroNetworkingData,
    database: macroNetworkingData,
    storage: macroNetworkingData,
    authentication: macroNetworkingData,
    firebase: macroNetworkingData,
    uiComponents: macroUiMedia,
    'Widgets': macroUiMedia,
    animation: macroUiMedia,
    charts: macroUiMedia,
    forms: macroUiMedia,
    maps: macroUiMedia,
    mediaCamera: macroUiMedia,
    'Camera': macroUiMedia,
    'Image Processing': macroUiMedia,
    'Audio': macroUiMedia,
    'Video': macroUiMedia,
    mlAi: macroUiMedia,
    testing: macroTestingDevTools,
    developmentTools: macroTestingDevTools,
    utilities: utilities,
    miscellaneous: miscellaneous,
  };

  /// Priority order used to sort sections inside `pubspec.yaml`.
  static const List<String> priorityOrder = <String>[
    sdk,
    macroCoreState,
    stateManagement,
    navigation,
    macroNetworkingData,
    networking,
    'HTTP Clients',
    database,
    storage,
    authentication,
    firebase,
    macroUiMedia,
    uiComponents,
    'Widgets',
    animation,
    charts,
    forms,
    maps,
    mediaCamera,
    'Camera',
    'Image Processing',
    'Audio',
    'Video',
    mlAi,
    macroTestingDevTools,
    testing,
    developmentTools,
    utilities,
    miscellaneous,
  ];

  /// Returns the parent macro-group for [category].
  static String toMacroGroup(String category) {
    return macroGroupMap[category] ?? category;
  }
}
