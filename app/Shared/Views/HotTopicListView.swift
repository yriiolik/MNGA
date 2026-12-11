//
//  HotTopicListView.swift
//  NGA
//
//  Created by Bugen Zhao on 7/5/21.
//

import Foundation
import SwiftUI

struct HotTopicListInnerView: View {
  typealias DateRange = HotTopicListRequest.DateRange
  typealias DataSource = PagingDataSource<HotTopicListResponse, Topic>

  let forum: Forum
  let range: DateRange
  let triggerRefresh: Bool

  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  @StateObject var dataSource: DataSource

  static func build(forum: Forum, range: DateRange, triggerRefresh: Bool = false) -> Self {
    let dataSource = DataSource(
      buildRequest: { _ in
        .hotTopicList(HotTopicListRequest.with {
          $0.id = forum.id
          $0.range = range
          $0.fetchPageLimit = 5
        })
      },
      onResponse: { response in
        let items = response.topics
        return (items, 1)
      },
      id: \.id,
    )

    return Self(forum: forum, range: range, triggerRefresh: triggerRefresh, dataSource: dataSource)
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
              OuterScreenHeaderView(kicker: forum.name, title: "Hot Topics".localized, subtitle: range.description)
            }
            Section {
              EmptyView().id("top-placeholder")
              SafeForEach($dataSource.items, id: \.id) { topic in
                TopicRowLinkView(topic: topic)
              }
            }
          } else {
            Section(header: Text(range.description)) {
              SafeForEach($dataSource.items, id: \.id) { topic in
                TopicRowLinkView(topic: topic)
              }
            }
          }
        }.mayGroupedListStyle()
      }
    }
    .refreshable(dataSource: dataSource, triggerRefresh: triggerRefresh)
  }
}

struct HotTopicListView: View {
  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  let forum: Forum

  @State var range = HotTopicListRequest.DateRange.day
  @State private var triggerRefresh = false

  static func build(forum: Forum) -> Self {
    Self(forum: forum)
  }

  @ViewBuilder
  var rangeMenu: some View {
    Menu {
      Section {
        Picker(selection: $range.animation(), label: Text("Range")) {
          ForEach(HotTopicListRequest.DateRange.allCases, id: \.rawValue) { range in
            Label(range.description, systemImage: range.icon)
              .tag(range)
          }
        }
      }
    } label: {
      Label("Range", systemImage: "calendar")
    }
  }

  var body: some View {
    HotTopicListInnerView.build(forum: forum, range: range, triggerRefresh: triggerRefresh)
      .id(range)
      .navigationTitle(outerVerticalEdge != nil ? "" : "Hot Topics")
      .if(outerVerticalEdge == nil) { $0.maybeNavigationSubtitle(forum.name) }
      .toolbar {
        if outerVerticalEdge != nil {
          MaybeToolbarSpacer(.flexible, placement: .bottomBar)
          ToolbarItem(placement: .bottomBar) {
            Button(action: { triggerRefresh.toggle() }) {
              Label("Refresh", systemImage: "arrow.clockwise")
            }
          }
          MaybeToolbarSpacer(.fixed, placement: .bottomBar)
          ToolbarItem(placement: .bottomBar) { rangeMenu }
        } else {
          ToolbarItem(placement: .navigationBarTrailing) { rangeMenu }
        }
      }
  }
}
