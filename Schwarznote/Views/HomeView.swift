//
//  HomeView.swift
//  Schwarznote
//

import SwiftUI

/// Account screen when logged in: avatar, nickname, and log out.
struct HomeView: View {
    @Environment(AuthModel.self) private var auth
    let user: XHSUser?

    var body: some View {
        VStack(spacing: 24) {
            AsyncImage(url: user?.avatarURL.flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
            .frame(width: 112, height: 112)
            .clipShape(Circle())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)

            VStack(spacing: 6) {
                Text(user?.nickname ?? "已登录")
                    .font(.title.bold())

                if user == nil {
                    Text("已恢复登录信息，但暂时无法获取账号资料")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Button("退出登录", role: .destructive) {
                auth.logOut()
            }
            .liquidGlassButton()
            .padding(.top, 8)
        }
        .padding(40)
        .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
