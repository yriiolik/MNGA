//
//  TopicHistoryListView.swift
//  NGA
//
//  Created by Bugen Zhao on 7/5/21.
//

import Foundation
import SwiftUI

struct TopicHistoryListView: View {
  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  @StateObject var dataSource: PagingDataSource<TopicHistoryResponse, TopicSnapshot>
  @StateObject var search = BasicSearchModel()
  @State private var triggerRefresh = false

  static func build() -> Self {
    let dataSource = PagingDataSource<TopicHistoryResponse, TopicSnapshot>(
      buildRequest: { _ in
        .topicHistory(TopicHistoryRequest.with {
          $0.limit = 1000
        })
      },
      onResponse: { response in
        let items = response.topics
        return (items, 1)
      },
      id: \.topicSnapshot.id,
    )

    return Self(dataSource: dataSource)
  }

  func topicLink(@Binding snapshot: TopicSnapshot) -> some View {
    let topic = Binding(
      get: {
        // Set the post date to the snapshot timestamp for display.
        var topic = snapshot.topicSnapshot
        let snapshotDate = snapshot.timestamp / 1000 // snapshot timestamp is in milliseconds
        topic.postDate = snapshotDate
        topic.lastPostDate = snapshotDate
        return topic
      },
      set: {
        snapshot.topicSnapshot = $0
      },
    )

    return TopicRowLinkView(topic: topic, dimmedSubject: false)
  }

  var body: some View {
    Group {
      if dataSource.notLoaded {
        ProgressView()
          .onAppear { dataSource.initialLoad() }
      } else if dataSource.items.isEmpty {
        ContentUnavailableView("No History", systemImage: "clock")
      } else if let text = search.commitedText,
                !dataSource.items.contains(where: { $0.topicSnapshot.subject.full.contains(text) })
      {
        ContentUnavailableView("No Results", systemImage: "magnifyingglass")
      } else {
        List {
          if outerVerticalEdge != nil {
            Section {
              OuterScreenHeaderView(title: "History".localized)
              if search.isOuterSearchPresented {
                OuterScreenSearchBarRow(model: search, prompt: "Search History".localized)
              }
            }
          }
          Section {
            EmptyView().id("top-placeholder")
            SafeForEach(
              $dataSource.items,
              id: \.topicSnapshot.id,
              where: { search.commitedText == nil || $0.topicSnapshot.subject.full.contains(search.commitedText!) },
            ) { snapshotBinding in
              topicLink($snapshot: snapshotBinding)
            }
          }
        }
      }
    }
    .navigationTitle(outerVerticalEdge != nil ? "" : "History")
    .refreshable(dataSource: dataSource, triggerRefresh: triggerRefresh)
    .mayGroupedListStyle()
    .searchable(model: search, prompt: "Search History".localized)
    .toolbar {
      if outerVerticalEdge != nil {
        MaybeToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
          Button(action: { triggerRefresh.toggle() }) {
            if dataSource.isRefreshing, !dataSource.notLoaded {
              ProgressView()
            } else {
              Label("Refresh", systemImage: "arrow.clockwise")
            }
          }
        }
        MaybeToolbarSpacer(.fixed, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
          Button(action: {
            if search.isOuterSearchPresented {
              search.dismissOuterSearch()
            } else {
              search.activateOuterSearch()
            }
          }) {
            Label("Search", systemImage: search.isOuterSearchPresented ? "xmark" : "magnifyingglass")
          }
        }
      }
    }
  }
}
