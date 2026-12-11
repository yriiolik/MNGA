//
//  ForumListView.swift
//  NGA
//
//  Created by Bugen Zhao on 6/30/21.
//

import Foundation
import SwiftUI
import SwiftUIX

struct ForumListView: View {
  @EnvironmentObject var schemes: SchemesModel
  @EnvironmentObject var paywall: PaywallModel
  @EnvironmentObject var currentUser: CurrentUserModel

  @StateObject var favorites = FavoriteForumsStorage.shared
  @StateObject var searchModel = GlobalSearchModel()
  @StateObject var prefs = PreferencesStorage.shared
  @StateObject var authStorage = AuthStorage.shared
  @StateObject var notis = NotificationModel.shared

  @State var categories = [Category]()

  @AppStorage("collapsedCategories") var collapsedCategories = JSONRepr(inner: Set<String>())

  // Only when a binding of `isExpanded` is provided, the section is collapsible.
  func isCategoryExpanded(_ id: String) -> Binding<Bool> {
    .init(
      get: { !collapsedCategories.inner.contains(id) },
      set: { if $0 { collapsedCategories.inner.remove(id) } else { collapsedCategories.inner.insert(id) } },
    )
  }

  @Environment(\.usesColumnLayout) var usesColumnLayout
  @Environment(\.outerVerticalEdge) var outerVerticalEdge

  var isOuterScreen: Bool {
    outerVerticalEdge != nil
  }

  // HACK: do not use @Environment, which causes some sheets (like PostReplyView) popped unexpectedly
  @State var editMode = EditMode.inactive

  @ViewBuilder
  func buildFavoriteSectionLink(_ forum: Forum) -> some View {
    ForumRowLinkView(forum: forum, showFavorite: false)
  }

  @ViewBuilder
  func buildNormalLink(_ forum: Forum) -> some View {
    ForumRowLinkView(forum: forum, showFavorite: true)
  }

  var favoritesSection: some View {
    Section(isExpanded: isCategoryExpanded("MNGA-Favorites")) {
      if favorites.favoriteForums.isEmpty {
        VStack(alignment: .center, spacing: 4) {
          HStack(alignment: .center, spacing: 4) {
            Image(systemName: "star.slash")
            Text("No Favorites")
          }
          .font(.callout)
          Text("Swipe a forum to mark it as favorite")
            .multilineTextAlignment(.center)
            .font(.footnote)
        }
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity, alignment: .center)
      } else {
        ForEach(favorites.favoriteForums, id: \.idDescription) { forum in
          buildFavoriteSectionLink(forum)
        }.onDelete { offsets in
          favorites.remove(atOffsets: offsets)
        }
        .onMove { from, to in
          favorites.move(fromOffsets: from, toOffset: to)
        }
        // Hack for disordering after `onMove`
        .id(favorites.favoriteForums.hashValue)
      }
    } header: {
      HStack(alignment: .center) {
        Text("Favorites")
        Spacer()
        if favorites.useRemoteFavoriteForums {
          Image(systemName: favorites.synced ? "checkmark.icloud.fill" : "icloud.dashed")
            .font(.callout)
        }
      }
    }
    .task { await favorites.initialSync() }
    .onChange(of: authStorage.authInfo) { Task { await favorites.sync() } }
    .animation(.default, value: favorites.favoriteForums)
  }

  var filteredCategories: [Category] {
    categories.filter { !(prefs.hideMNGAMeta && $0.id == "mnga") }
  }

  var allForumsSection: some View {
    Group {
      if categories.isEmpty {
        LoadingRowView()
          .task { await loadData() }
      } else {
        ForEach(filteredCategories, id: \.id) { category in
          Section(category.name, isExpanded: isCategoryExpanded(category.id)) {
            ForEach(category.forums, id: \.idDescription) { forum in
              buildNormalLink(forum)
            }
          }
        }
      }
    }
  }

  @ViewBuilder
  var filterIcon: some View {
    switch favorites.filterMode {
    case .favoritesOnly:
      Image(systemName: "line.horizontal.3.decrease.circle.fill")
        .foregroundColor(.accentColor)
        .apply {
          if #available(iOS 26.0, *) {
            $0.scaleEffect(1.6)
          } else {
            $0
          }
        }
    case .all:
      Image(systemName: "line.horizontal.3.decrease".maybeCircledSymbol)
    }
  }

  @ViewBuilder
  var filterMenu: some View {
    Menu {
      Button(action: { editMode = .active }) {
        Label("Edit Favorites", systemImage: "list.star")
      }

      Toggle(isOn: $favorites.useRemoteFavoriteForums.animation().withPlusCheck(.syncForums)) {
        Label("Sync Favorites", systemImage: favorites.useRemoteFavoriteForums ? "icloud" : "icloud.slash")
      }

      Picker(selection: $favorites.filterMode.animation(), label: Text("Filters")) {
        ForEach(FavoriteForumsStorage.FilterMode.allCases, id: \.rawValue) { mode in
          Label(mode.rawValue.localized, systemImage: mode.icon)
            .tag(mode)
        }
      }
      .menuActionDismissBehavior(.disabled)

      if favorites.filterMode == .all {
        Section {
          if collapsedCategories.inner.isEmpty {
            Button(action: { collapsedCategories.inner.formUnion(categories.map(\.id)) }) {
              Label("Collapse All Categories", systemImage: "chevron.up")
            }
          } else {
            Button(action: { collapsedCategories.inner.removeAll() }) {
              Label("Expand All Categories", systemImage: "chevron.down")
            }
          }
        }
      }
    } label: {
      filterIcon
    }
  }

  @ViewBuilder
  var filter: some View {
    if editMode == .active {
      EditButton().environment(\.editMode, $editMode)
    } else {
      filterMenu
    }
  }

  @ViewBuilder
  var index: some View {
    List {
      if isOuterScreen {
        Section {
          OuterScreenHeaderView(title: title, isRoot: true)
          if searchModel.isOuterSearchPresented {
            OuterScreenSearchBarRow(model: searchModel, prompt: "Search".localized)
          }
        }
      }
      favoritesSection
      if favorites.filterMode == .all {
        allForumsSection
          .environment(\.editMode, .constant(.inactive))
      }
    }
    .environment(\.editMode, $editMode)
    // https://stackoverflow.com/a/79319001
    .animation(.default, value: collapsedCategories)
  }

  @ViewBuilder
  var unlockButton: some View {
    if !usesColumnLayout {
      Button(action: { paywall.isShowingModal = true }) {
        Text(paywall.status.tryOrUnlock).bold()
      }
      .if(paywall.status.shouldUseProminent) { $0.buttonStyle(.borderedProminent) }
    } else {
      Button(action: { paywall.isShowingModal = true }) {
        Image(systemName: "sparkles")
          .foregroundColor(.accentColor)
      }
    }
  }

  @ViewBuilder
  var outerOmniMenu: some View {
    Menu {
      // Tier 1: top quick-action ControlGroup
      ControlGroup {
        Button(action: { searchModel.activateOuterSearch() }) {
          Label("Search", systemImage: "magnifyingglass")
        }
        if currentUser.user != nil {
          Button(action: { notis.showingFromUserMenu = true }) {
            Label(
              "Notifications",
              systemImage: notis.unreadCount > 0 ? "bell.badge.fill" : "bell",
            )
          }
        }
        Button(action: { prefs.showing = true }) {
          Label("Settings", systemImage: "gear")
        }
      }

      // Tier 1: high-frequency direct actions
      Section {
        if schemes.canTryNavigateToPasteboardURL {
          Button(action: schemes.navigateToPasteboardURL) {
            Label("Navigate Pasteboard Link", systemImage: "arrow.right.page.on.clipboard")
          }
        }

        if searchModel.isOuterSearchPresented || !searchModel.text.isEmpty {
          Button(action: { searchModel.dismissOuterSearch() }) {
            Label("Exit Search", systemImage: "xmark.circle")
          }
        }

        if currentUser.user != nil {
          NavigationLink(destination: FavoriteTopicListView().hidesOverlaidSidebar()) {
            Label("Favorite Topics", systemImage: "bookmark")
          }
          PlusCheckNavigationLink(destination: TopicHistoryListView.build().hidesOverlaidSidebar(), feature: .topicHistory) {
            Label("History", systemImage: "clock")
          }
          PlusCheckNavigationLink(destination: ShortMessageListView.build().hidesOverlaidSidebar(), feature: .shortMessage) {
            Label("Short Messages", systemImage: "message")
          }
        } else {
          Button(action: {
            authStorage.clearCurrentAuth()
            if !authStorage.signedIn {
              authStorage.isSigning = true
            }
          }) {
            Label("Sign In", systemImage: "person.crop.circle.badge.plus")
          }
        }

        Button(action: {
          withAnimation {
            favorites.filterMode = (favorites.filterMode == .all ? .favoritesOnly : .all)
          }
        }) {
          Label(
            favorites.filterMode == .all ? "Favorites Only" : "All Forums",
            systemImage: "line.horizontal.3.decrease.circle",
          )
        }
      }

      // Tier 2: account & forum management
      Menu {
        if let user = currentUser.user {
          NavigationLink(destination: UserProfileView.build(user: user).hidesOverlaidSidebar()) {
            Label("My Profile", systemImage: "person.text.rectangle")
          }
        }

        Button(action: {
          editMode = (editMode == .active ? .inactive : .active)
        }) {
          Label(
            editMode == .active ? "Done Editing" : "Edit Favorites",
            systemImage: "list.star",
          )
        }

        Toggle(isOn: $favorites.useRemoteFavoriteForums.animation().withPlusCheck(.syncForums)) {
          Label("Sync Favorites", systemImage: favorites.useRemoteFavoriteForums ? "icloud" : "icloud.slash")
        }

        if favorites.filterMode == .all {
          if collapsedCategories.inner.isEmpty {
            Button(action: { collapsedCategories.inner.formUnion(categories.map(\.id)) }) {
              Label("Collapse All Categories", systemImage: "chevron.up")
            }
          } else {
            Button(action: { collapsedCategories.inner.removeAll() }) {
              Label("Expand All Categories", systemImage: "chevron.down")
            }
          }
        }

        // Tier 3: accounts, Plus, and about
        Menu {
          if authStorage.signedIn {
            if authStorage.allAuthInfos.count > 1 {
              Picker("Accounts", selection: $authStorage.authInfo) {
                ForEach(authStorage.allAuthInfos.sorted(by: { $0.uid < $1.uid }), id: \.uid) { info in
                  Text(info.cachedName.isEmpty ? info.uid : info.cachedName).tag(info)
                }
              }.disableWithPlusCheck(.multiAccount)
                .onChange(of: authStorage.authInfo) { FavoriteFolderModel.shared.reset() }
            }
            Button(action: { withPlusCheck(.multiAccount) { authStorage.isSigning = true } }) {
              Label("Add Account", systemImage: "person.crop.circle.fill.badge.plus")
            }
            Button(role: .destructive, action: { authStorage.clearCurrentAuth() }) {
              Label("Sign Out", systemImage: "person.crop.circle.fill.badge.minus")
            }
          }
          if !paywall.status.isPaid {
            Button(action: { paywall.isShowingModal = true }) {
              Label("Unlock Plus", systemImage: "sparkles")
            }
          }
          NavigationLink(destination: AboutView()) {
            Label("About & Feedback", systemImage: "hands.sparkles")
          }
        } label: {
          Label("More & Account", systemImage: "ellipsis.circle")
        }
      } label: {
        Label("Account & Forums", systemImage: "person.crop.circle")
      }
    } label: {
      OuterScreenOmniMenuLabel()
    }
  }

  @ToolbarContentBuilder
  var toolbar: some ToolbarContent {
    if isOuterScreen {
      MaybeToolbarSpacer(.flexible, placement: .bottomBar)
      ToolbarItem(placement: .bottomBar) { outerOmniMenu }
    } else {
      ToolbarItem(placement: .navigationBarLeading) { UserMenuView() }
      if !usesColumnLayout {
        NotificationToolbarItem(
          placement: .navigationBarLeading,
          show: .fromUserMenu,
        )
      }

      if !paywall.status.isPaid {
        ToolbarItem(placement: .navigationBarTrailing) { unlockButton }
        MaybeToolbarSpacer(.fixed, placement: .navigationBarTrailing)
      }
      ToolbarItem(placement: .navigationBarTrailing) { filter }

      MaybeBottomBarSearchToolbarItem(asSpacer: false)

      if schemes.canTryNavigateToPasteboardURL {
        MaybeToolbarSpacer(placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
          Button(action: schemes.navigateToPasteboardURL) {
            HStack {
              Image(systemName: "arrow.right.page.on.clipboard")
              Text("Navigate")
            }
          }
          .buttonStyle(.borderedProminent)
        }
      }
    }
  }

  var title: String {
    if paywall.status.isPaid, prefs.showPlusInTitle {
      "MNGA 𝐏𝐥𝐮𝐬"
    } else if paywall.isUnlocked {
      "MNGA"
    } else {
      "MNGA Lite"
    }
  }

  var body: some View {
    Group {
      if searchModel.text != "" {
        GlobalSearchView(model: searchModel)
      } else {
        index
      }
    }
    .searchable(model: searchModel, prompt: "Search".localized)
    .refreshable { await loadData(); await favorites.sync() }
    .navigationTitle(isOuterScreen ? "" : title)
    .navigationBarTitleDisplayMode(isOuterScreen ? .inline : .large)
    .outerScreenFullBleedList(fallbackSidebar: true, forceShowDock: searchModel.isOuterSearchPresented) // collapsible on regular/standard layouts
    .toolbar { toolbar }
    .onChange(of: authStorage.authInfo.uid, initial: true) {
      if isOuterScreen {
        currentUser.loadData(uid: $1)
      }
    }
    .if(isOuterScreen) {
      $0.navigationDestination(isPresented: $notis.showingFromUserMenu) { NotificationListView() }
    }
  }

  func loadData() async {
    let res: Result<ForumListResponse, LogicError> = await logicCallAsync(.forumList(.with { _ in }))
    if case let .success(response) = res {
      withAnimation {
        categories = response.categories
      }
    }
  }
}

struct ForumListView_Previews: PreviewProvider {
  static var previews: some View {
    AuthedPreview {
      NavigationView {
        ForumListView()
      }
    }
  }
}
