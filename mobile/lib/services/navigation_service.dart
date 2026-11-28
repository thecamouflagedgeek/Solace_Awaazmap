import '../models/route_model.dart';
import 'api_service.dart';

class NavigationService {
  const NavigationService(this.api);
  final ApiService api;

  Future<RouteModel> requestRoute(NavigationRequest request) async =>
      RouteModel.fromJson(
        await api.request<Map<String, dynamic>>(
          'POST',
          '/navigation/route',
          data: request.toJson(),
        ),
      );
}
