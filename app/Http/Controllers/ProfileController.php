<?php

namespace App\Http\Controllers;

use App\Support\AuditLog;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class ProfileController extends Controller
{
    public function edit()
    {
        return view('profile.edit', ['user' => Auth::user()]);
    }

    public function update(Request $request)
    {
        $user = Auth::user();

        $data = $request->validate([
            'name' => 'required|string|max:255',
            'email' => 'required|email|max:255|unique:users,email,'.$user->id,
            'password' => 'nullable|string|min:8|confirmed',
        ]);

        if (! $request->filled('password')) {
            unset($data['password']);
        }

        $user->update($data);

        AuditLog::record('user.profile_updated', ['user_id' => $user->id]);

        return redirect(route('profile.edit'))->with('message', 'Profilo aggiornato con successo');
    }
}
