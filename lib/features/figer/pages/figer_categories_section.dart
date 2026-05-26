part of 'figer_page.dart';

extension _FigerProfileSection on _FigerPageState {
  Widget _buildProfileBody() {
      final profileName = _profileName();
      final profilePhone = _profilePhone();
      final profileEmail = _profileEmail();
      final profileCity = _profileCity();
      final profileAddress = _profileAddress();
      final profileImageUrl = _profileImageUrl();

      return RefreshIndicator(
        onRefresh: _loadOrders,
        child: ListView(
          key: const PageStorageKey('figer_profile_body'),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 118),
          children: [
            ProfileHeaderSection(
              name: profileName,
              phone: profilePhone,
              email: profileEmail,
              imageUrl: profileImageUrl,
              onEditTap: () {},
            ),
            const SizedBox(height: 16),
            _StatsOpenButton(
              onTap: _openProfileStatsPage,
            ),
            const SizedBox(height: 16),
            _MyOrdersOpenButton(
              onTap: _openMyOrdersPage,
            ),
            const SizedBox(height: 16),
            ProfileQuickActionsSection(
              onEditProfileTap: () {},
              onWalletTap: _openWalletPage,
              onSupportTap: _openSupportSheet,
              onNotificationsTap: _loadOrders,
            ),
            const SizedBox(height: 16),
            ProfileInfoSection(
              fullName: profileName,
              phone: profilePhone,
              email: profileEmail,
              city: profileCity,
              address: profileAddress,
            ),
            const SizedBox(height: 16),
            ProfileMenuSection(
              onOrdersTap: _openMyOrdersPage,
              onFavoritesTap: () {},
              onAddressesTap: () {},
              onSettingsTap: () {},
              onLogoutTap: _performLogout,
            ),
            if (_isLoadingOrders) ...[
              const SizedBox(height: 16),
              const Center(child: CircularProgressIndicator()),
            ],
          ],
        ),
      );
    }
}
