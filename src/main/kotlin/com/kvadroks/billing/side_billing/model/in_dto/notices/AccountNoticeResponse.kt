package com.kvadroks.billing.side_billing.model.in_dto.notices

data class AccountNoticeResponse(
    val uid: Long,
    val notices: List<com.kvadroks.billing.side_billing.model.in_dto.notices.NoticeResponse>
)
