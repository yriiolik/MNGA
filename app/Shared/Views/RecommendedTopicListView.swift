//
//  RecommendedTopicListView.swift
//  MNGA
//
//  Created by Bugen Zhao on 2021/10/4.
//

import Foundation
import SwiftUI

struct RecommendedTopicListView: View {
  typealias DataSource = PagingDataSource<TopicListResponse, Topic>

  let forum: Forum

  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  @StateObject var dataSource: DataSource
  @State private var triggerRefresh = false

  static func build(forum: Forum) -> Self {
    let dataSource = DataSource(
      buildRequest: { page in
        .topicList(TopicListRequest.with {
          $0.id = forum.id
          $0.page = UInt32(page)
          $0.order = .postDate
          $0.recommendedOnly = true
        })
      },
      onResponse: { response in
        let items = response.topics
        let pages = response.pages
        return (items, Int(pages))
      },
      id: \.id,
    )

    return Self(forum: forum, dataSource: dataSource)
  }

  var body: some View {
    Group {
      if dataSource.notLoaded {
        ProgressView()
          .onAppear { dataSource.initialLoad() }
      } else {
        List {
          if outerVerticalEdge != nil {
            Section {
              OuterScreenHeaderView(kicker: forum.name, title: "Recommended Topics".localized)
            }
          }
          Section {
            EmptyView().id("top-placeholder")
            SafeForEach($dataSource.items, id: \.id) { topic in
              TopicRowLinkView(topic: topic, useTopicPostDate: true)
                .onAppear { dataSource.loadMoreIfNeeded(currentItem: topic.w) }
            }
          }
        }
        .mayGroupedListStyle()
      }
    }.navigationTitle(outerVerticalEdge != nil ? "" : "Recommended Topics")
      .if(outerVerticalEdge == nil) { $0.maybeNavigationSubtitle(forum.name) }
      .refreshable(dataSource: dataSource, triggerRefresh: triggerRefresh)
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
        }
      }
  }
}
