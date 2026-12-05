import SwiftUI
import ChiffresCore

struct IOSLogPaymentSheet: View {
    @Environment(IOSAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let document: BillingDocument

    @State private var amountText: String
    @State private var paymentDate: Date = Date()
    @State private var methodName: String = "Bank Transfer"
    @State private var reference: String = ""
    @State private var notes: String = ""

    init(document: BillingDocument) {
        self.document = document
        _amountText = State(initialValue: document.balanceDecimal.rounded(scale: 2).exactString)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Invoice") {
                    LabeledContent("Number", value: document.number)
                    LabeledContent("Client", value: appState.clientName(for: document.clientId))
                    LabeledContent("Open Balance", value: SwissFormat.amount(document.balanceDecimal, currency: document.currencyCode))
                }

                Section("Payment Details") {
                    HStack {
                        Text(document.currencyCode).foregroundStyle(.secondary)
                        TextField("Amount", text: $amountText).keyboardType(.decimalPad)
                    }
                    DatePicker("Payment Date", selection: $paymentDate, displayedComponents: .date)
                    TextField("Method (e.g. BCF, Twint)", text: $methodName)
                    TextField("Reference (optional)", text: $reference)
                    TextField("Notes (optional)", text: $notes)
                }
            }
            .navigationTitle("Log Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let amt = Decimal.parse(amountText)
                        guard amt > 0 else { return }
                        appState.logPayment(
                            for: document,
                            amount: amt,
                            paymentDate: paymentDate,
                            methodName: methodName.trimmingCharacters(in: .whitespacesAndNewlines),
                            reference: reference,
                            notes: notes
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(Decimal.parse(amountText) <= 0)
                }
            }
            .onAppear {
                if let defMethod = appState.paymentMethods.first(where: { $0.id == document.paymentMethodId })?.name
                    ?? appState.paymentMethods.first(where: \.isDefault)?.name,
                   !defMethod.isEmpty {
                    methodName = defMethod
                }
            }
        }
    }
}
