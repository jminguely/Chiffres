import SwiftUI
import AppKit
import ChiffresCore

struct CatalogView: View {
    @Environment(AppState.self) private var appState

    @State private var selectedId: String?
    @State private var draftItem: CatalogItem?
    @State private var richController = RichFormattingController()

    var body: some View {
        ResizableSplitView(
            initialLeadingWidth: 300,
            minLeadingWidth: 260,
            maxLeadingWidth: 390,
            minTrailingWidth: 420
        ) {
            VStack(spacing: 0) {
                HStack {
                    Text("Catalog (\(appState.catalogItems.filter { !$0.archived }.count))")
                        .font(.headline)
                    Spacer()
                    Button { addNew() } label: { Label("New", systemImage: "plus") }
                        .buttonStyle(.chiffresPrimaryCompact)
                }
                .padding(14)
                Divider()

                List(appState.catalogItems.filter { !$0.archived }, selection: $selectedId) { item in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(item.title).fontWeight(.medium)
                            if !item.notes.isEmpty {
                                Text(InlineMarkup.plainText(from: item.notes)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Text(SwissFormat.amount(item.unitPriceDecimal, currency: item.currencyCode))
                            .font(.callout.monospacedDigit())
                    }
                    .padding(.vertical, 3)
                    .tag(item.id)
                }
                .listStyle(.inset)
            }
        } trailing: {
            if let item = draftItem {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(item.title.isEmpty ? "Catalog Item" : item.title).font(.title2.weight(.semibold))
                        Spacer()
                        Button("Delete", role: .destructive) { deleteSelected() }
                        Button("Save") { saveSelected() }.buttonStyle(.chiffresPrimary)
                    }

                    Form {
                        TextField("Title", text: binding(\.title))
                        TextField("Default Quantity", text: binding(\.quantity))
                        TextField("Unit (e.g. h, mois, empty)", text: binding(\.unit))
                        TextField("Unit Price", text: binding(\.unitPrice))
                        LabeledContent("Currency") {
                            ChiffresMenuPicker(
                                selection: binding(\.currencyCode),
                                options: appState.currencies.map { ($0.code, $0.code) },
                                placeholder: "CHF"
                            )
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text("Default Description / Notes").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                RichFormattingToolbarButtons(controller: richController)
                            }

                            ScrollView {
                                InlineRichTextEditor(
                                    markup: binding(\.notes),
                                    placeholder: "Description / bullet points...",
                                    fontFamily: "",
                                    fontSize: 12,
                                    textColor: .labelColor,
                                    isEditable: true,
                                    minHeight: 108,
                                    controller: richController
                                )
                                .padding(6)
                            }
                            .frame(height: 120)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                            )
                        }
                    }
                    Spacer()
                }
                .padding(20)
            } else {
                ContentUnavailableView("Select a Catalog Item", systemImage: "shippingbox")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedId == nil { selectedId = appState.catalogItems.first?.id }
            syncDraft()
        }
        .onChange(of: selectedId) { _, _ in syncDraft() }
    }

    private func binding<T>(_ kp: WritableKeyPath<CatalogItem, T>) -> Binding<T> {
        Binding(get: { draftItem![keyPath: kp] }, set: { draftItem?[keyPath: kp] = $0 })
    }

    private func syncDraft() {
        draftItem = appState.catalogItems.first(where: { $0.id == selectedId })
    }

    private func addNew() {
        guard let store = appState.store else { return }
        let newItem = CatalogItem(title: "New Service", quantity: 1, unitPrice: 120)
        do {
            try store.saveCatalogItem(newItem, markLocallyModified: false)
            appState.reloadAll()
            selectedId = newItem.id
            syncDraft()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func saveSelected() {
        guard let item = draftItem, let store = appState.store else { return }
        do {
            try store.saveCatalogItem(item)
            appState.reloadAll()
            appState.showToast("Saved catalog item")
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }

    private func deleteSelected() {
        guard let id = draftItem?.id, let store = appState.store else { return }
        do {
            try store.deleteCatalogItem(id: id)
            appState.reloadAll()
            selectedId = appState.catalogItems.first?.id
            syncDraft()
        } catch {
            appState.errorAlertMessage = error.localizedDescription
        }
    }
}
